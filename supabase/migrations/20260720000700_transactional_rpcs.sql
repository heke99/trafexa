begin;

create table app.number_sequences (
  organization_id uuid not null references app.organizations(id) on delete cascade,
  sequence_key text not null,
  current_value bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (organization_id, sequence_key)
);

create or replace function app.next_number(p_organization_id uuid, p_sequence_key text, p_prefix text)
returns text
language plpgsql
security definer
set search_path = pg_catalog, app
as $$
declare
  v_value bigint;
begin
  insert into app.number_sequences(organization_id, sequence_key, current_value)
  values (p_organization_id, p_sequence_key, 1)
  on conflict (organization_id, sequence_key)
  do update set current_value = app.number_sequences.current_value + 1, updated_at = now()
  returning current_value into v_value;

  return p_prefix || '-' || to_char(current_date, 'YYYY') || '-' || lpad(v_value::text, 6, '0');
end;
$$;

create or replace function app.create_transport_order(
  p_organization_id uuid,
  p_payload jsonb,
  p_idempotency_key text,
  p_payload_hash text,
  p_request_id text default null,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, app, integration, audit
as $$
declare
  v_existing integration.idempotency_records%rowtype;
  v_transport app.transport_orders%rowtype;
  v_stop jsonb;
  v_location_id uuid;
  v_sequence integer;
  v_response jsonb;
begin
  perform app.require_permission(p_organization_id, 'transport.create');

  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'idempotency_key_required' using errcode = '22023';
  end if;

  select * into v_existing
  from integration.idempotency_records
  where organization_id = p_organization_id
    and scope = 'transport.create'
    and idempotency_key = p_idempotency_key
  for update;

  if found then
    if v_existing.payload_hash <> p_payload_hash then
      raise exception 'idempotency_payload_mismatch' using errcode = '23505';
    end if;
    if v_existing.completed_at is not null then
      return v_existing.response_body;
    end if;
    raise exception 'idempotency_request_in_progress' using errcode = '55P03';
  end if;

  insert into integration.idempotency_records(
    organization_id, scope, idempotency_key, payload_hash, locked_until
  ) values (
    p_organization_id, 'transport.create', p_idempotency_key, p_payload_hash, now() + interval '60 seconds'
  );

  if jsonb_array_length(coalesce(p_payload->'stops', '[]'::jsonb)) < 2 then
    raise exception 'at_least_two_stops_required' using errcode = '22023';
  end if;

  insert into app.transport_orders(
    organization_id, customer_id, external_reference, order_number, transport_type,
    service_level, priority, status, currency_code, source, metadata, created_by
  ) values (
    p_organization_id,
    (p_payload->>'customerId')::uuid,
    nullif(p_payload->>'externalReference',''),
    app.next_number(p_organization_id, 'transport_order', 'TRX'),
    p_payload->>'transportType',
    coalesce(p_payload->>'serviceLevel','standard'),
    coalesce((p_payload->>'priority')::integer,50),
    'draft',
    coalesce(p_payload->>'currency','SEK'),
    coalesce(p_payload->>'source','api'),
    coalesce(p_payload->'metadata','{}'::jsonb),
    auth.uid()
  ) returning * into v_transport;

  for v_stop in select value from jsonb_array_elements(p_payload->'stops')
  loop
    v_sequence := (v_stop->>'sequence')::integer;
    insert into app.locations(
      organization_id, customer_id, name, address_line_1, address_line_2,
      postal_code, city, country_code, timezone, coordinates
    ) values (
      p_organization_id,
      v_transport.customer_id,
      v_stop->'location'->>'name',
      v_stop->'location'->>'addressLine1',
      nullif(v_stop->'location'->>'addressLine2',''),
      v_stop->'location'->>'postalCode',
      v_stop->'location'->>'city',
      upper(v_stop->'location'->>'countryCode'),
      v_stop->'location'->>'timezone',
      case when v_stop->'location' ? 'latitude' and v_stop->'location' ? 'longitude'
        then st_setsrid(st_makepoint((v_stop->'location'->>'longitude')::double precision, (v_stop->'location'->>'latitude')::double precision),4326)::geography
        else null end
    ) returning id into v_location_id;

    insert into app.stops(
      organization_id, transport_order_id, location_id, stop_type, sequence_number,
      window_start, window_end, service_minutes, instructions
    ) values (
      p_organization_id, v_transport.id, v_location_id,
      (v_stop->>'type')::app.stop_type, v_sequence,
      nullif(v_stop->>'windowStart','')::timestamptz,
      nullif(v_stop->>'windowEnd','')::timestamptz,
      coalesce((v_stop->>'serviceMinutes')::integer,0),
      nullif(v_stop->>'instructions','')
    );
  end loop;

  insert into app.transport_requirements(organization_id, transport_order_id, requirement_code, requirement_value, is_hard_requirement)
  select p_organization_id, v_transport.id, key, value, true
  from jsonb_each(coalesce(p_payload->'requirements','{}'::jsonb));

  insert into app.transport_status_events(
    organization_id, transport_order_id, from_status, to_status, version, actor_user_id,
    actor_type, source, payload, request_id, correlation_id
  ) values (
    p_organization_id, v_transport.id, null, 'draft', 0, auth.uid(),
    'user', coalesce(p_payload->>'source','api'), '{}'::jsonb, p_request_id, p_correlation_id
  );

  perform integration.append_domain_event(
    p_organization_id, 'transport.created', 'transport_order', v_transport.id,
    jsonb_build_object('transport_order_id',v_transport.id,'order_number',v_transport.order_number,'status',v_transport.status),
    p_request_id, p_correlation_id
  );
  perform audit.write_log(
    p_organization_id, 'transport.created', 'transport_order', v_transport.id,
    null, to_jsonb(v_transport), '{}'::jsonb, p_request_id, p_correlation_id
  );

  v_response := jsonb_build_object(
    'data', jsonb_build_object(
      'id', v_transport.id,
      'order_number', v_transport.order_number,
      'status', v_transport.status,
      'status_version', v_transport.status_version
    )
  );

  update integration.idempotency_records
  set response_status = 201, response_body = v_response, resource_id = v_transport.id,
      completed_at = now(), locked_until = null
  where organization_id = p_organization_id
    and scope = 'transport.create'
    and idempotency_key = p_idempotency_key;

  return v_response;
end;
$$;

create or replace function app.transition_transport_status(
  p_transport_order_id uuid,
  p_to_status app.transport_status,
  p_expected_version bigint,
  p_source text,
  p_reason_code text default null,
  p_payload jsonb default '{}'::jsonb,
  p_request_id text default null,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, app, dispatch, integration, audit, fleet
as $$
declare
  v_transport app.transport_orders%rowtype;
  v_transition app.allowed_transport_transitions%rowtype;
  v_is_assigned_driver boolean;
  v_next_version bigint;
begin
  select * into v_transport from app.transport_orders where id = p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode = 'P0002'; end if;
  if v_transport.status_version <> p_expected_version then
    return jsonb_build_object('changed',false,'reason','version_conflict','current_version',v_transport.status_version,'current_status',v_transport.status);
  end if;

  select * into v_transition
  from app.allowed_transport_transitions
  where from_status = v_transport.status and to_status = p_to_status;
  if not found then
    return jsonb_build_object('changed',false,'reason','invalid_status_transition','current_status',v_transport.status,'requested_status',p_to_status);
  end if;

  if v_transition.required_permission is not null then
    perform app.require_permission(v_transport.organization_id, v_transition.required_permission);
  else
    select exists (
      select 1 from dispatch.assignments a
      join fleet.drivers d on d.organization_id = a.organization_id and d.id = a.driver_id
      where a.transport_order_id = v_transport.id and a.status = 'active' and d.user_id = auth.uid()
    ) into v_is_assigned_driver;
    if not v_is_assigned_driver and not app.has_permission(v_transport.organization_id,'transport.update') then
      raise exception 'permission_denied:transport_status' using errcode = '42501';
    end if;
  end if;

  v_next_version := v_transport.status_version + 1;
  update app.transport_orders
  set status = p_to_status,
      status_version = v_next_version,
      completed_at = case when p_to_status = 'completed' then now() else completed_at end,
      cancelled_at = case when p_to_status = 'cancelled' then now() else cancelled_at end
  where id = v_transport.id;

  insert into app.transport_status_events(
    organization_id, transport_order_id, from_status, to_status, version, actor_user_id,
    actor_type, source, reason_code, payload, request_id, correlation_id
  ) values (
    v_transport.organization_id, v_transport.id, v_transport.status, p_to_status, v_next_version,
    auth.uid(), 'user', p_source, p_reason_code, coalesce(p_payload,'{}'::jsonb), p_request_id, p_correlation_id
  );

  perform integration.append_domain_event(
    v_transport.organization_id, 'transport.status_changed', 'transport_order', v_transport.id,
    jsonb_build_object('from',v_transport.status,'to',p_to_status,'version',v_next_version),
    p_request_id,p_correlation_id
  );
  perform audit.write_log(
    v_transport.organization_id, 'transport.status_changed', 'transport_order', v_transport.id,
    jsonb_build_object('status',v_transport.status,'version',v_transport.status_version),
    jsonb_build_object('status',p_to_status,'version',v_next_version),
    jsonb_build_object('reason_code',p_reason_code),p_request_id,p_correlation_id
  );

  return jsonb_build_object('changed',true,'status',p_to_status,'version',v_next_version);
end;
$$;

create or replace function app.correct_transport_status(
  p_transport_order_id uuid,
  p_corrects_event_id uuid,
  p_to_status app.transport_status,
  p_reason_code text,
  p_payload jsonb default '{}'::jsonb,
  p_request_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, app, integration, audit
as $$
declare
  v_transport app.transport_orders%rowtype;
  v_event app.transport_status_events%rowtype;
  v_next_version bigint;
begin
  select * into v_transport from app.transport_orders where id = p_transport_order_id for update;
  if not found then raise exception 'transport_not_found'; end if;
  perform app.require_permission(v_transport.organization_id,'transport.correct_status');
  select * into v_event from app.transport_status_events where id = p_corrects_event_id and transport_order_id = p_transport_order_id;
  if not found then raise exception 'status_event_not_found'; end if;
  if p_reason_code is null or length(p_reason_code) < 3 then raise exception 'correction_reason_required'; end if;

  v_next_version := v_transport.status_version + 1;
  update app.transport_orders set status = p_to_status, status_version = v_next_version where id = p_transport_order_id;
  insert into app.transport_status_events(
    organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,
    reason_code,payload,is_correction,corrects_event_id,request_id
  ) values (
    v_transport.organization_id,v_transport.id,v_transport.status,p_to_status,v_next_version,auth.uid(),'user','correction',
    p_reason_code,p_payload,true,p_corrects_event_id,p_request_id
  );
  perform integration.append_domain_event(v_transport.organization_id,'transport.status_corrected','transport_order',v_transport.id,
    jsonb_build_object('from',v_transport.status,'to',p_to_status,'corrects_event_id',p_corrects_event_id,'reason_code',p_reason_code),p_request_id,p_request_id);
  perform audit.write_log(v_transport.organization_id,'transport.status_corrected','transport_order',v_transport.id,
    jsonb_build_object('status',v_transport.status),jsonb_build_object('status',p_to_status),jsonb_build_object('reason_code',p_reason_code,'corrects_event_id',p_corrects_event_id),p_request_id,p_request_id);
  return jsonb_build_object('corrected',true,'status',p_to_status,'version',v_next_version);
end;
$$;

create or replace function dispatch.accept_offer(
  p_offer_id uuid,
  p_expected_version bigint,
  p_device_request_id text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, dispatch, app, fleet, integration, audit
as $$
declare
  v_offer dispatch.dispatch_offers%rowtype;
  v_transport app.transport_orders%rowtype;
  v_recipient dispatch.offer_recipients%rowtype;
  v_candidate dispatch.dispatch_candidates%rowtype;
  v_driver fleet.drivers%rowtype;
  v_assignment dispatch.assignments%rowtype;
  v_idempotency integration.idempotency_records%rowtype;
  v_response jsonb;
  v_next_version bigint;
  v_assigned_version bigint;
begin
  if auth.uid() is null then raise exception 'authentication_required' using errcode = '28000'; end if;
  if p_device_request_id is null or length(p_device_request_id) < 8 then raise exception 'device_request_id_required' using errcode = '22023'; end if;

  select * into v_offer from dispatch.dispatch_offers where id = p_offer_id for update;
  if not found then return jsonb_build_object('accepted',false,'reason','offer_not_found'); end if;

  select * into v_driver
  from fleet.drivers
  where organization_id = v_offer.organization_id and user_id = auth.uid() and status = 'active';
  if not found then raise exception 'driver_profile_required' using errcode = '42501'; end if;

  select * into v_recipient
  from dispatch.offer_recipients
  where offer_id = v_offer.id and driver_id = v_driver.id
  for update;
  if not found then raise exception 'offer_not_addressed_to_driver' using errcode = '42501'; end if;

  select * into v_idempotency
  from integration.idempotency_records
  where organization_id = v_offer.organization_id
    and scope = 'offer.accept:' || p_offer_id::text
    and idempotency_key = p_device_request_id
  for update;
  if found and v_idempotency.completed_at is not null then return v_idempotency.response_body; end if;
  if not found then
    insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
    values(v_offer.organization_id,'offer.accept:' || p_offer_id::text,p_device_request_id,encode(digest(p_offer_id::text || ':' || p_expected_version::text,'sha256'),'hex'),now()+interval '60 seconds');
  end if;

  if v_offer.version <> p_expected_version then
    v_response := jsonb_build_object('accepted',false,'reason','version_conflict','current_version',v_offer.version);
  elsif v_offer.status <> 'active' then
    v_response := jsonb_build_object('accepted',false,'reason',case when v_offer.status='accepted' then 'assignment_already_taken' else 'offer_not_active' end);
  elsif v_offer.expires_at <= now() then
    update dispatch.dispatch_offers set status='expired',version=version+1 where id=v_offer.id;
    update dispatch.offer_recipients set status='expired',responded_at=now() where offer_id=v_offer.id and status in ('queued','sent','viewed');
    v_response := jsonb_build_object('accepted',false,'reason','offer_expired');
  else
    select * into v_candidate from dispatch.dispatch_candidates where id=v_recipient.candidate_id;
    if not found or not v_candidate.qualified then
      v_response := jsonb_build_object('accepted',false,'reason','resource_no_longer_qualified');
    else
      select * into v_transport from app.transport_orders where id=v_offer.transport_order_id for update;
      if v_transport.status not in ('dispatching','assigned') or exists(select 1 from dispatch.assignments where transport_order_id=v_transport.id and status='active') then
        v_response := jsonb_build_object('accepted',false,'reason','assignment_already_taken');
      else
        insert into dispatch.assignments(
          organization_id,transport_order_id,dispatch_run_id,offer_id,driver_id,vehicle_id,carrier_id,
          status,assigned_at,accepted_at,created_by
        ) values (
          v_offer.organization_id,v_offer.transport_order_id,v_offer.dispatch_run_id,v_offer.id,v_driver.id,v_candidate.vehicle_id,v_driver.carrier_id,
          'active',now(),now(),auth.uid()
        ) returning * into v_assignment;

        update dispatch.dispatch_offers
        set status='accepted',version=version+1,accepted_at=now(),accepted_by_driver_id=v_driver.id
        where id=v_offer.id;
        update dispatch.offer_recipients set status='accepted',responded_at=now() where id=v_recipient.id;
        update dispatch.dispatch_offers set status='withdrawn',version=version+1
          where transport_order_id=v_transport.id and id<>v_offer.id and status in ('pending','active');
        update dispatch.offer_recipients r set status='withdrawn',responded_at=now()
          where r.offer_id in (select id from dispatch.dispatch_offers where transport_order_id=v_transport.id and id<>v_offer.id)
            and r.status in ('queued','sent','viewed');
        update dispatch.dispatch_runs set status='completed',completed_at=now() where id=v_offer.dispatch_run_id;

        if v_transport.status = 'dispatching' then
          v_assigned_version := v_transport.status_version + 1;
          insert into app.transport_status_events(
            organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload
          ) values (
            v_transport.organization_id,v_transport.id,'dispatching','assigned',v_assigned_version,auth.uid(),'driver','dispatch.accept_offer',
            jsonb_build_object('offer_id',v_offer.id,'assignment_id',v_assignment.id)
          );
          v_next_version := v_assigned_version + 1;
          insert into app.transport_status_events(
            organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload
          ) values (
            v_transport.organization_id,v_transport.id,'assigned','accepted',v_next_version,auth.uid(),'driver','dispatch.accept_offer',
            jsonb_build_object('offer_id',v_offer.id,'assignment_id',v_assignment.id)
          );
        else
          v_next_version := v_transport.status_version + 1;
          insert into app.transport_status_events(
            organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload
          ) values (
            v_transport.organization_id,v_transport.id,'assigned','accepted',v_next_version,auth.uid(),'driver','dispatch.accept_offer',
            jsonb_build_object('offer_id',v_offer.id,'assignment_id',v_assignment.id)
          );
        end if;
        update app.transport_orders set status='accepted',status_version=v_next_version where id=v_transport.id;

        perform integration.append_domain_event(v_offer.organization_id,'offer.accepted','dispatch_offer',v_offer.id,
          jsonb_build_object('offer_id',v_offer.id,'transport_order_id',v_transport.id,'driver_id',v_driver.id,'assignment_id',v_assignment.id));
        perform integration.append_domain_event(v_offer.organization_id,'assignment.created','assignment',v_assignment.id,
          jsonb_build_object('assignment_id',v_assignment.id,'transport_order_id',v_transport.id,'driver_id',v_driver.id));
        perform audit.write_log(v_offer.organization_id,'offer.accepted','dispatch_offer',v_offer.id,null,to_jsonb(v_offer),
          jsonb_build_object('assignment_id',v_assignment.id,'device_request_id',p_device_request_id));

        v_response := jsonb_build_object('accepted',true,'reason',null,'assignment_id',v_assignment.id,'transport_order_id',v_transport.id,'status','accepted','status_version',v_next_version);
      end if;
    end if;
  end if;

  update integration.idempotency_records
  set response_status=200,response_body=v_response,resource_id=case when v_response->>'assignment_id' is not null then (v_response->>'assignment_id')::uuid else null end,completed_at=now(),locked_until=null
  where organization_id=v_offer.organization_id and scope='offer.accept:' || p_offer_id::text and idempotency_key=p_device_request_id;
  return v_response;
exception
  when unique_violation then
    v_response := jsonb_build_object('accepted',false,'reason','assignment_already_taken');
    update integration.idempotency_records set response_status=200,response_body=v_response,completed_at=now(),locked_until=null
    where organization_id=v_offer.organization_id and scope='offer.accept:' || p_offer_id::text and idempotency_key=p_device_request_id;
    return v_response;
end;
$$;

create or replace function dispatch.expire_offers(p_limit integer default 500)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, dispatch, integration
as $$
declare
  v_count integer;
  v_offer record;
begin
  v_count := 0;
  for v_offer in
    select id,organization_id,transport_order_id from dispatch.dispatch_offers
    where status='active' and expires_at<=now()
    order by expires_at
    for update skip locked
    limit greatest(1,least(p_limit,5000))
  loop
    update dispatch.dispatch_offers set status='expired',version=version+1 where id=v_offer.id;
    update dispatch.offer_recipients set status='expired',responded_at=now() where offer_id=v_offer.id and status in ('queued','sent','viewed');
    perform integration.append_domain_event(v_offer.organization_id,'offer.expired','dispatch_offer',v_offer.id,jsonb_build_object('transport_order_id',v_offer.transport_order_id));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function integration.materialize_webhook_deliveries(p_limit integer default 500)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, integration
as $$
declare
  v_count integer;
begin
  with events as (
    select e.id,e.organization_id,e.event_type
    from integration.domain_events e
    where e.published_at is null
    order by e.created_at
    for update skip locked
    limit greatest(1,least(p_limit,5000))
  ), inserted as (
    insert into integration.webhook_deliveries(organization_id,subscription_id,domain_event_id)
    select e.organization_id,s.id,e.id
    from events e
    join integration.webhook_subscriptions s on s.organization_id=e.organization_id and s.is_active and e.event_type=any(s.event_types)
    on conflict do nothing
    returning 1
  ), marked as (
    update integration.domain_events e set published_at=now()
    where e.id in (select id from events)
    returning 1
  )
  select count(*) into v_count from marked;
  return v_count;
end;
$$;

grant execute on function app.create_transport_order(uuid,jsonb,text,text,text,text) to authenticated, service_role;
grant execute on function app.transition_transport_status(uuid,app.transport_status,bigint,text,text,jsonb,text,text) to authenticated, service_role;
grant execute on function app.correct_transport_status(uuid,uuid,app.transport_status,text,jsonb,text) to authenticated, service_role;
grant execute on function dispatch.accept_offer(uuid,bigint,text) to authenticated, service_role;
revoke execute on function dispatch.expire_offers(integer) from public, anon, authenticated;
revoke execute on function integration.materialize_webhook_deliveries(integer) from public, anon, authenticated;
grant execute on function dispatch.expire_offers(integer) to service_role;
grant execute on function integration.materialize_webhook_deliveries(integer) to service_role;

commit;
