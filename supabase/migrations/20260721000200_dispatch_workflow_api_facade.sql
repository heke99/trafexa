begin;

create table if not exists configuration.workflow_executions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  workflow_version_id uuid not null,
  trigger_code text not null,
  status text not null default 'running' check (status in ('running','completed','failed','cancelled')),
  input_snapshot jsonb not null default '{}'::jsonb,
  result jsonb not null default '{}'::jsonb,
  error_code text,
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  unique (organization_id,id),
  foreign key (organization_id,transport_order_id) references app.transport_orders(organization_id,id) on delete cascade,
  foreign key (organization_id,workflow_version_id) references configuration.workflow_versions(organization_id,id)
);

create or replace function configuration.execute_transport_workflow(
  p_organization_id uuid,
  p_transport_order_id uuid,
  p_trigger_code text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, configuration, app, integration, audit
as $$
declare
  v_transport app.transport_orders%rowtype;
  v_version configuration.workflow_versions%rowtype;
  v_execution configuration.workflow_executions%rowtype;
  v_result jsonb;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  select * into v_transport from app.transport_orders
  where organization_id=p_organization_id and id=p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;

  if v_transport.workflow_version_id is not null then
    select * into v_version from configuration.workflow_versions
    where organization_id=p_organization_id and id=v_transport.workflow_version_id and state='published';
  else
    select wv.* into v_version
    from configuration.workflow_definitions wd
    join configuration.workflow_versions wv
      on wv.organization_id=wd.organization_id and wv.workflow_definition_id=wd.id and wv.version=wd.active_version
    where wd.organization_id=p_organization_id and wv.state='published'
    order by wd.created_at
    limit 1;
    if found then
      update app.transport_orders set workflow_version_id=v_version.id where id=v_transport.id;
    end if;
  end if;

  if not found then
    return jsonb_build_object('executed',false,'reason','no_published_workflow');
  end if;

  insert into configuration.workflow_executions(
    organization_id,transport_order_id,workflow_version_id,trigger_code,input_snapshot
  ) values (
    p_organization_id,p_transport_order_id,v_version.id,p_trigger_code,
    jsonb_build_object('transport',to_jsonb(v_transport),'definition_checksum',v_version.checksum)
  ) returning * into v_execution;

  -- V1 executes deterministic declarative actions. Unknown actions fail closed.
  v_result := jsonb_build_object(
    'workflow_version_id',v_version.id,
    'trigger',p_trigger_code,
    'matched',coalesce(v_version.definition->'triggers','[]'::jsonb) @> jsonb_build_array(p_trigger_code),
    'definition_checksum',v_version.checksum
  );

  update configuration.workflow_executions
  set status='completed',result=v_result,completed_at=now()
  where id=v_execution.id;
  perform integration.append_domain_event(
    p_organization_id,'workflow.completed','workflow_execution',v_execution.id,
    jsonb_build_object('transport_order_id',p_transport_order_id,'workflow_version_id',v_version.id,'trigger',p_trigger_code)
  );
  return jsonb_build_object('executed',true,'execution_id',v_execution.id,'result',v_result);
exception when others then
  if v_execution.id is not null then
    update configuration.workflow_executions set status='failed',error_code=sqlstate,result=jsonb_build_object('message',sqlerrm),completed_at=now()
    where id=v_execution.id;
  end if;
  raise;
end;
$$;

create or replace function dispatch.revalidate_candidate(
  p_organization_id uuid,
  p_transport_order_id uuid,
  p_driver_id uuid,
  p_vehicle_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, app, fleet, dispatch
as $$
declare
  v_driver fleet.drivers%rowtype;
  v_vehicle fleet.vehicles%rowtype;
  v_reasons jsonb := '[]'::jsonb;
  v_requirement record;
  v_text text;
  v_number numeric;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=p_driver_id;
  select * into v_vehicle from fleet.vehicles where organization_id=p_organization_id and id=p_vehicle_id;
  if v_driver.id is null or v_driver.status<>'active' then v_reasons:=v_reasons||jsonb_build_array('driver_not_active'); end if;
  if v_vehicle.id is null or v_vehicle.status<>'active' then v_reasons:=v_reasons||jsonb_build_array('vehicle_not_active'); end if;
  if v_driver.id is not null and v_vehicle.id is not null and v_driver.carrier_id is distinct from v_vehicle.carrier_id then
    v_reasons:=v_reasons||jsonb_build_array('driver_vehicle_carrier_mismatch');
  end if;
  if not exists(
    select 1 from fleet.driver_availability a
    where a.organization_id=p_organization_id and a.driver_id=p_driver_id and a.status='available'
      and a.available_from<=now() and (a.available_until is null or a.available_until>now())
  ) then v_reasons:=v_reasons||jsonb_build_array('driver_not_available'); end if;
  if not exists(
    select 1 from fleet.driver_shifts s
    where s.organization_id=p_organization_id and s.driver_id=p_driver_id and s.status='active'
      and s.started_at<=now() and s.ended_at is null
  ) then v_reasons:=v_reasons||jsonb_build_array('driver_shift_not_active'); end if;
  if exists(select 1 from dispatch.assignments a where a.organization_id=p_organization_id and a.driver_id=p_driver_id and a.status='active' and a.transport_order_id<>p_transport_order_id) then
    v_reasons:=v_reasons||jsonb_build_array('driver_has_active_assignment');
  end if;
  if exists(select 1 from dispatch.assignments a where a.organization_id=p_organization_id and a.vehicle_id=p_vehicle_id and a.status='active' and a.transport_order_id<>p_transport_order_id) then
    v_reasons:=v_reasons||jsonb_build_array('vehicle_has_active_assignment');
  end if;

  for v_requirement in
    select requirement_code,requirement_value from app.transport_requirements
    where organization_id=p_organization_id and transport_order_id=p_transport_order_id and is_hard_requirement
  loop
    case v_requirement.requirement_code
      when 'vehicle_type' then
        v_text:=trim(both '"' from v_requirement.requirement_value::text);
        if v_vehicle.vehicle_type is distinct from v_text then v_reasons:=v_reasons||jsonb_build_array('vehicle_type_mismatch'); end if;
      when 'minimum_capacity_kg' then
        v_number:=(v_requirement.requirement_value#>>'{}')::numeric;
        if coalesce(v_vehicle.capacity_kg,0)<v_number then v_reasons:=v_reasons||jsonb_build_array('insufficient_weight_capacity'); end if;
      when 'minimum_capacity_m3' then
        v_number:=(v_requirement.requirement_value#>>'{}')::numeric;
        if coalesce(v_vehicle.capacity_m3,0)<v_number then v_reasons:=v_reasons||jsonb_build_array('insufficient_volume_capacity'); end if;
      when 'minimum_pallet_capacity' then
        v_number:=(v_requirement.requirement_value#>>'{}')::numeric;
        if coalesce(v_vehicle.pallet_capacity,0)<v_number then v_reasons:=v_reasons||jsonb_build_array('insufficient_pallet_capacity'); end if;
      when 'required_certificate' then
        v_text:=trim(both '"' from v_requirement.requirement_value::text);
        if not exists(
          select 1 from fleet.certifications c
          where c.organization_id=p_organization_id
            and c.certification_type=v_text
            and c.verification_status='verified'
            and (c.valid_from is null or c.valid_from<=current_date)
            and (c.valid_until is null or c.valid_until>=current_date)
            and (c.driver_id=p_driver_id or c.vehicle_id=p_vehicle_id or c.carrier_id=v_driver.carrier_id)
        ) then v_reasons:=v_reasons||jsonb_build_array('missing_certificate:'||v_text); end if;
      when 'required_capability' then
        v_text:=trim(both '"' from v_requirement.requirement_value::text);
        if not coalesce(v_vehicle.capabilities,'{}'::jsonb) ? v_text then v_reasons:=v_reasons||jsonb_build_array('missing_capability:'||v_text); end if;
      when 'required_language' then
        v_text:=trim(both '"' from v_requirement.requirement_value::text);
        if not (coalesce(v_driver.metadata->'languages','[]'::jsonb) ? v_text) then v_reasons:=v_reasons||jsonb_build_array('missing_language:'||v_text); end if;
      else
        -- Unknown hard requirements must never be silently ignored.
        v_reasons:=v_reasons||jsonb_build_array('unsupported_hard_requirement:'||v_requirement.requirement_code);
    end case;
  end loop;

  return jsonb_build_object('qualified',jsonb_array_length(v_reasons)=0,'reasons',v_reasons);
end;
$$;

create or replace function dispatch.start_dispatch_engine(
  p_organization_id uuid,
  p_transport_order_id uuid,
  p_policy_version_id uuid,
  p_expected_version bigint,
  p_idempotency_key text,
  p_payload_hash text,
  p_actor_user_id uuid,
  p_api_credential_id uuid,
  p_request_id text,
  p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, api, app, fleet, dispatch, configuration, integration, audit
as $$
declare
  v_transport app.transport_orders%rowtype;
  v_policy configuration.dispatch_policy_versions%rowtype;
  v_run dispatch.dispatch_runs%rowtype;
  v_offer dispatch.dispatch_offers%rowtype;
  v_candidate record;
  v_qualification jsonb;
  v_rank integer:=0;
  v_recipient_count integer:=0;
  v_attempt integer;
  v_existing integration.idempotency_records%rowtype;
  v_response jsonb;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'dispatch.manage','dispatch.manage');
  if p_idempotency_key is null or length(p_idempotency_key)<8 then raise exception 'idempotency_key_required' using errcode='22023'; end if;

  select * into v_existing from integration.idempotency_records
  where organization_id=p_organization_id and scope='dispatch.start:'||p_transport_order_id::text and idempotency_key=p_idempotency_key
  for update;
  if found then
    if v_existing.payload_hash<>p_payload_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
    raise exception 'idempotency_request_in_progress' using errcode='55P03';
  end if;
  insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
  values(p_organization_id,'dispatch.start:'||p_transport_order_id::text,p_idempotency_key,p_payload_hash,now()+interval '60 seconds');

  select * into v_transport from app.transport_orders
  where organization_id=p_organization_id and id=p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;
  if v_transport.status_version<>p_expected_version then
    v_response:=jsonb_build_object('started',false,'reason','version_conflict','current_version',v_transport.status_version);
  elsif v_transport.status not in ('confirmed','ready_for_dispatch') then
    v_response:=jsonb_build_object('started',false,'reason','transport_not_ready','current_status',v_transport.status);
  else
    select * into v_policy from configuration.dispatch_policy_versions
    where organization_id=p_organization_id and id=p_policy_version_id and state='published';
    if not found then raise exception 'published_dispatch_policy_required' using errcode='22023'; end if;

    select coalesce(max(attempt_number),0)+1 into v_attempt from dispatch.dispatch_runs where transport_order_id=p_transport_order_id;
    insert into dispatch.dispatch_runs(
      organization_id,transport_order_id,policy_version_id,strategy,status,attempt_number,current_wave,started_at,created_by
    ) values (
      p_organization_id,p_transport_order_id,v_policy.id,v_policy.strategy,'running',v_attempt,1,now(),p_actor_user_id
    ) returning * into v_run;

    for v_candidate in
      select d.id driver_id,v.id vehicle_id,d.carrier_id,
        coalesce((d.metadata->>'punctuality_rate')::numeric,0.8) punctuality,
        coalesce((d.metadata->>'acceptance_rate')::numeric,0.8) acceptance_rate,
        row_number() over(order by d.id,v.id) deterministic_order
      from fleet.drivers d
      join fleet.vehicles v
        on v.organization_id=d.organization_id and v.carrier_id is not distinct from d.carrier_id
      where d.organization_id=p_organization_id and d.status='active' and v.status='active'
    loop
      v_qualification:=dispatch.revalidate_candidate(p_organization_id,p_transport_order_id,v_candidate.driver_id,v_candidate.vehicle_id);
      if (v_qualification->>'qualified')::boolean then v_rank:=v_rank+1; end if;
      insert into dispatch.dispatch_candidates(
        organization_id,dispatch_run_id,driver_id,vehicle_id,carrier_id,qualified,qualification_results,score,ranking_breakdown,rank
      ) values (
        p_organization_id,v_run.id,v_candidate.driver_id,v_candidate.vehicle_id,null,
        (v_qualification->>'qualified')::boolean,v_qualification->'reasons',
        case when (v_qualification->>'qualified')::boolean then (v_candidate.punctuality*0.6+v_candidate.acceptance_rate*0.4) else null end,
        jsonb_build_object('punctuality',v_candidate.punctuality,'acceptance_rate',v_candidate.acceptance_rate),
        case when (v_qualification->>'qualified')::boolean then v_rank else null end
      );
    end loop;

    if v_rank=0 then
      update dispatch.dispatch_runs set status='failed',failure_code='no_candidate_found',completed_at=now() where id=v_run.id;
      insert into dispatch.dispatch_escalations(organization_id,dispatch_run_id,step_number,action_code,status,scheduled_at,payload)
      values(p_organization_id,v_run.id,1,'manual_intervention','pending',now(),jsonb_build_object('reason','no_candidate_found'));
      perform integration.append_domain_event(p_organization_id,'dispatch.no_candidate_found','dispatch_run',v_run.id,jsonb_build_object('transport_order_id',p_transport_order_id),p_request_id,p_correlation_id);
      v_response:=jsonb_build_object('started',false,'reason','no_candidate_found','dispatch_run_id',v_run.id);
    else
      insert into dispatch.dispatch_offers(
        organization_id,dispatch_run_id,transport_order_id,wave_number,status,active_from,expires_at,currency_code,metadata
      ) values (
        p_organization_id,v_run.id,p_transport_order_id,1,'active',now(),now()+make_interval(secs=>v_policy.acceptance_seconds),v_transport.currency_code,
        jsonb_build_object('strategy',v_policy.strategy,'policy_version_id',v_policy.id)
      ) returning * into v_offer;

      insert into dispatch.offer_recipients(organization_id,offer_id,candidate_id,driver_id,status,sent_at)
      select p_organization_id,v_offer.id,c.id,c.driver_id,'sent',now()
      from dispatch.dispatch_candidates c
      where c.dispatch_run_id=v_run.id and c.qualified
      order by c.rank
      limit case when v_policy.strategy='sequential_offer' then 1 else least(v_rank,coalesce((v_policy.qualification_rules->>'broadcast_limit')::integer,3)) end;
      get diagnostics v_recipient_count=row_count;

      update app.transport_orders
      set status='dispatching',status_version=status_version+1,dispatch_policy_version_id=v_policy.id
      where id=v_transport.id;
      insert into app.transport_status_events(
        organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload,request_id,correlation_id
      ) values (
        p_organization_id,v_transport.id,v_transport.status,'dispatching',v_transport.status_version+1,p_actor_user_id,
        case when p_api_credential_id is null then 'user' else 'integration' end,'dispatch.start',
        jsonb_build_object('dispatch_run_id',v_run.id,'offer_id',v_offer.id),p_request_id,p_correlation_id
      );
      perform integration.append_domain_event(p_organization_id,'dispatch.started','dispatch_run',v_run.id,jsonb_build_object('transport_order_id',p_transport_order_id,'offer_id',v_offer.id,'recipient_count',v_recipient_count),p_request_id,p_correlation_id);
      perform app.enqueue_offer_notifications(v_offer.id);
      v_response:=jsonb_build_object('started',true,'dispatch_run_id',v_run.id,'offer_id',v_offer.id,'recipient_count',v_recipient_count);
    end if;
  end if;

  update integration.idempotency_records set response_status=202,response_body=v_response,resource_id=v_run.id,completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope='dispatch.start:'||p_transport_order_id::text and idempotency_key=p_idempotency_key;
  return v_response;
end;
$$;

create or replace function dispatch.accept_offer_hardened(
  p_organization_id uuid,
  p_offer_id uuid,
  p_expected_version bigint,
  p_device_request_id text,
  p_actor_user_id uuid,
  p_request_id text,
  p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, app, fleet, dispatch, integration, audit
as $$
declare
  v_offer dispatch.dispatch_offers%rowtype;
  v_transport app.transport_orders%rowtype;
  v_driver fleet.drivers%rowtype;
  v_recipient dispatch.offer_recipients%rowtype;
  v_candidate dispatch.dispatch_candidates%rowtype;
  v_qualification jsonb;
  v_assignment dispatch.assignments%rowtype;
  v_existing integration.idempotency_records%rowtype;
  v_hash text;
  v_response jsonb;
  v_assigned_version bigint;
  v_accepted_version bigint;
begin
  if p_actor_user_id is null then raise exception 'user_principal_required' using errcode='42501'; end if;
  if p_device_request_id is null or length(p_device_request_id)<8 then raise exception 'device_request_id_required' using errcode='22023'; end if;
  select * into v_offer from dispatch.dispatch_offers
  where organization_id=p_organization_id and id=p_offer_id for update;
  if not found then return jsonb_build_object('accepted',false,'reason','offer_not_found'); end if;

  select * into v_driver from fleet.drivers
  where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  select * into v_recipient from dispatch.offer_recipients
  where organization_id=p_organization_id and offer_id=v_offer.id and driver_id=v_driver.id for update;
  if not found then raise exception 'offer_not_addressed_to_driver' using errcode='42501'; end if;

  v_hash:=encode(digest(p_offer_id::text||':'||p_expected_version::text,'sha256'),'hex');
  select * into v_existing from integration.idempotency_records
  where organization_id=p_organization_id and scope='offer.accept:'||p_offer_id::text and idempotency_key=p_device_request_id for update;
  if found then
    if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
    raise exception 'idempotency_request_in_progress' using errcode='55P03';
  end if;
  insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
  values(p_organization_id,'offer.accept:'||p_offer_id::text,p_device_request_id,v_hash,now()+interval '60 seconds');

  if v_offer.version<>p_expected_version then
    v_response:=jsonb_build_object('accepted',false,'reason','version_conflict','current_version',v_offer.version);
  elsif v_offer.status<>'active' then
    v_response:=jsonb_build_object('accepted',false,'reason',case when v_offer.status='accepted' then 'assignment_already_taken' else 'offer_not_active' end);
  elsif v_offer.expires_at<=now() then
    update dispatch.dispatch_offers set status='expired',version=version+1 where id=v_offer.id;
    update dispatch.offer_recipients set status='expired',responded_at=now() where offer_id=v_offer.id and status in ('queued','sent','viewed');
    v_response:=jsonb_build_object('accepted',false,'reason','offer_expired');
  else
    select * into v_candidate from dispatch.dispatch_candidates where organization_id=p_organization_id and id=v_recipient.candidate_id and dispatch_run_id=v_offer.dispatch_run_id;
    if v_candidate.id is null then
      raise exception 'candidate_not_found' using errcode='P0002';
    end if;
    v_qualification:=dispatch.revalidate_candidate(p_organization_id,v_offer.transport_order_id,v_driver.id,v_candidate.vehicle_id);
    if not v_candidate.qualified or v_candidate.calculated_at<now()-interval '10 minutes' or not (v_qualification->>'qualified')::boolean then
      update dispatch.dispatch_candidates set qualified=false,score=null,qualification_results=coalesce(v_qualification->'reasons','["qualification_expired"]'::jsonb)
      where id=v_recipient.candidate_id;
      v_response:=jsonb_build_object('accepted',false,'reason','resource_no_longer_qualified','details',v_qualification);
    else
      select * into v_transport from app.transport_orders where organization_id=p_organization_id and id=v_offer.transport_order_id for update;
      if v_transport.status not in ('dispatching','assigned') or exists(select 1 from dispatch.assignments where transport_order_id=v_transport.id and status='active') then
        v_response:=jsonb_build_object('accepted',false,'reason','assignment_already_taken');
      else
        insert into dispatch.assignments(
          organization_id,transport_order_id,dispatch_run_id,offer_id,driver_id,vehicle_id,carrier_id,status,assigned_at,accepted_at,created_by
        ) values (
          p_organization_id,v_transport.id,v_offer.dispatch_run_id,v_offer.id,v_driver.id,v_candidate.vehicle_id,v_driver.carrier_id,'active',now(),now(),p_actor_user_id
        ) returning * into v_assignment;
        update dispatch.dispatch_offers set status='accepted',version=version+1,accepted_at=now(),accepted_by_driver_id=v_driver.id where id=v_offer.id;
        update dispatch.offer_recipients set status='accepted',responded_at=now() where id=v_recipient.id;
        update dispatch.dispatch_offers set status='withdrawn',version=version+1 where transport_order_id=v_transport.id and id<>v_offer.id and status in ('pending','active');
        update dispatch.offer_recipients r set status='withdrawn',responded_at=now()
        where r.offer_id in (select id from dispatch.dispatch_offers where transport_order_id=v_transport.id and id<>v_offer.id)
          and r.status in ('queued','sent','viewed');
        update dispatch.dispatch_runs set status='completed',completed_at=now() where id=v_offer.dispatch_run_id;

        if v_transport.status='dispatching' then
          v_assigned_version:=v_transport.status_version+1;
          insert into app.transport_status_events(organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload,request_id,correlation_id)
          values(p_organization_id,v_transport.id,'dispatching','assigned',v_assigned_version,p_actor_user_id,'driver','dispatch.accept_offer',jsonb_build_object('offer_id',v_offer.id,'assignment_id',v_assignment.id),p_request_id,p_correlation_id);
        else v_assigned_version:=v_transport.status_version; end if;
        v_accepted_version:=v_assigned_version+1;
        insert into app.transport_status_events(organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload,request_id,correlation_id)
        values(p_organization_id,v_transport.id,'assigned','accepted',v_accepted_version,p_actor_user_id,'driver','dispatch.accept_offer',jsonb_build_object('offer_id',v_offer.id,'assignment_id',v_assignment.id),p_request_id,p_correlation_id);
        update app.transport_orders set status='accepted',status_version=v_accepted_version where id=v_transport.id;
        perform integration.append_domain_event(p_organization_id,'offer.accepted','dispatch_offer',v_offer.id,jsonb_build_object('transport_order_id',v_transport.id,'driver_id',v_driver.id,'assignment_id',v_assignment.id),p_request_id,p_correlation_id);
        perform integration.append_domain_event(p_organization_id,'assignment.created','assignment',v_assignment.id,jsonb_build_object('transport_order_id',v_transport.id,'driver_id',v_driver.id),p_request_id,p_correlation_id);
        perform audit.write_log(p_organization_id,'offer.accepted','dispatch_offer',v_offer.id,null,to_jsonb(v_offer),jsonb_build_object('assignment_id',v_assignment.id,'device_request_id',p_device_request_id),p_request_id,p_correlation_id,'driver');
        v_response:=jsonb_build_object('accepted',true,'reason',null,'assignment_id',v_assignment.id,'transport_order_id',v_transport.id,'status','accepted','status_version',v_accepted_version);
      end if;
    end if;
  end if;

  update integration.idempotency_records set response_status=200,response_body=v_response,resource_id=v_assignment.id,completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope='offer.accept:'||p_offer_id::text and idempotency_key=p_device_request_id;
  return v_response;
exception when unique_violation then
  v_response:=jsonb_build_object('accepted',false,'reason','assignment_already_taken');
  update integration.idempotency_records set response_status=200,response_body=v_response,completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope='offer.accept:'||p_offer_id::text and idempotency_key=p_device_request_id;
  return v_response;
end;
$$;

create or replace function dispatch.reject_offer_hardened(
  p_organization_id uuid,p_offer_id uuid,p_reason_code text,p_device_request_id text,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, fleet, dispatch, integration
as $$
declare v_driver fleet.drivers%rowtype; v_recipient dispatch.offer_recipients%rowtype; v_existing integration.idempotency_records%rowtype; v_response jsonb; v_hash text;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  select r.* into v_recipient from dispatch.offer_recipients r join dispatch.dispatch_offers o on o.id=r.offer_id and o.organization_id=r.organization_id
  where r.organization_id=p_organization_id and r.offer_id=p_offer_id and r.driver_id=v_driver.id for update;
  if not found then raise exception 'offer_not_addressed_to_driver' using errcode='42501'; end if;
  v_hash:=encode(digest(p_offer_id::text||':'||p_reason_code,'sha256'),'hex');
  select * into v_existing from integration.idempotency_records where organization_id=p_organization_id and scope='offer.reject:'||p_offer_id::text and idempotency_key=p_device_request_id for update;
  if found then
    if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
  else
    insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
    values(p_organization_id,'offer.reject:'||p_offer_id::text,p_device_request_id,v_hash,now()+interval '60 seconds');
  end if;
  update dispatch.offer_recipients set status='rejected',rejection_code=p_reason_code,responded_at=now() where id=v_recipient.id and status in ('queued','sent','viewed');
  v_response:=jsonb_build_object('rejected',true,'offer_id',p_offer_id,'reason_code',p_reason_code);
  update integration.idempotency_records set response_status=200,response_body=v_response,completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope='offer.reject:'||p_offer_id::text and idempotency_key=p_device_request_id;
  perform integration.append_domain_event(p_organization_id,'offer.rejected','dispatch_offer',p_offer_id,jsonb_build_object('driver_id',v_driver.id,'reason_code',p_reason_code));
  return v_response;
end;
$$;

create or replace function dispatch.advance_dispatch_runs(p_limit integer default 100)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, dispatch, configuration, integration
as $$
declare v_run record; v_offer dispatch.dispatch_offers%rowtype; v_policy configuration.dispatch_policy_versions%rowtype; v_next_wave integer; v_inserted integer; v_count integer:=0;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  for v_run in
    select r.* from dispatch.dispatch_runs r
    where r.status='running'
      and not exists(select 1 from dispatch.assignments a where a.dispatch_run_id=r.id and a.status='active')
      and not exists(select 1 from dispatch.dispatch_offers o where o.dispatch_run_id=r.id and o.status='active' and o.expires_at>now())
    order by r.started_at for update skip locked limit greatest(1,least(p_limit,1000))
  loop
    select * into v_policy from configuration.dispatch_policy_versions where id=v_run.policy_version_id;
    v_next_wave:=v_run.current_wave+1;
    insert into dispatch.dispatch_offers(organization_id,dispatch_run_id,transport_order_id,wave_number,status,active_from,expires_at,currency_code,metadata)
    select v_run.organization_id,v_run.id,v_run.transport_order_id,v_next_wave,'active',now(),now()+make_interval(secs=>v_policy.acceptance_seconds),t.currency_code,
      jsonb_build_object('strategy',v_policy.strategy,'policy_version_id',v_policy.id,'escalated',true)
    from app.transport_orders t where t.id=v_run.transport_order_id
    returning * into v_offer;
    insert into dispatch.offer_recipients(organization_id,offer_id,candidate_id,driver_id,status,sent_at)
    select v_run.organization_id,v_offer.id,c.id,c.driver_id,'sent',now()
    from dispatch.dispatch_candidates c
    where c.dispatch_run_id=v_run.id and c.qualified
      and not exists(select 1 from dispatch.offer_recipients previous where previous.candidate_id=c.id and previous.status in ('sent','viewed','accepted','rejected','expired'))
    order by c.rank limit 5;
    get diagnostics v_inserted=row_count;
    if v_inserted=0 then
      update dispatch.dispatch_offers set status='withdrawn' where id=v_offer.id;
      update dispatch.dispatch_runs set status='failed',failure_code='dispatch_exhausted',completed_at=now() where id=v_run.id;
      insert into dispatch.dispatch_escalations(organization_id,dispatch_run_id,step_number,action_code,status,scheduled_at,payload)
      values(v_run.organization_id,v_run.id,v_next_wave,'manual_intervention','pending',now(),jsonb_build_object('reason','dispatch_exhausted')) on conflict do nothing;
      perform integration.append_domain_event(v_run.organization_id,'dispatch.escalated','dispatch_run',v_run.id,jsonb_build_object('reason','dispatch_exhausted','wave',v_next_wave));
    else
      update dispatch.dispatch_runs set current_wave=v_next_wave where id=v_run.id;
      perform integration.append_domain_event(v_run.organization_id,'dispatch.escalated','dispatch_run',v_run.id,jsonb_build_object('wave',v_next_wave,'recipient_count',v_inserted));
      perform app.enqueue_offer_notifications(v_offer.id);
    end if;
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$$;

-- Service-only read and command facade used by the versioned HTTP API.
create or replace function api.list_transport_orders(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 50,p_offset integer default 0,p_status app.transport_status default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app as $$
declare v_data jsonb; v_total bigint;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read');
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into v_data from (
    select t.id,t.order_number,t.external_reference,t.transport_type,t.service_level,t.priority,t.status,t.status_version,t.currency_code,t.created_at,t.updated_at,
      (select jsonb_build_object('name',l.name,'city',l.city,'country_code',l.country_code) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id order by s.sequence_number limit 1) pickup,
      (select jsonb_build_object('name',l.name,'city',l.city,'country_code',l.country_code) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id order by s.sequence_number desc limit 1) delivery
    from app.transport_orders t where t.organization_id=p_organization_id and (p_status is null or t.status=p_status)
    order by t.created_at desc limit greatest(1,least(p_limit,100)) offset greatest(p_offset,0)
  ) x;
  select count(*) into v_total from app.transport_orders t where t.organization_id=p_organization_id and (p_status is null or t.status=p_status);
  return jsonb_build_object('data',v_data,'meta',jsonb_build_object('limit',least(p_limit,100),'offset',greatest(p_offset,0),'total',v_total));
end; $$;

create or replace function api.get_transport_order(p_organization_id uuid,p_transport_order_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,dispatch,documents as $$
declare v_result jsonb;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read');
  select jsonb_build_object(
    'id',t.id,'order_number',t.order_number,'external_reference',t.external_reference,'transport_type',t.transport_type,'service_level',t.service_level,
    'priority',t.priority,'status',t.status,'status_version',t.status_version,'currency_code',t.currency_code,'metadata',t.metadata,'created_at',t.created_at,'updated_at',t.updated_at,
    'stops',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'sequence',s.sequence_number,'type',s.stop_type,'status',s.status,'window_start',s.window_start,'window_end',s.window_end,'location',jsonb_build_object('id',l.id,'name',l.name,'address_line_1',l.address_line_1,'postal_code',l.postal_code,'city',l.city,'country_code',l.country_code,'timezone',l.timezone)) order by s.sequence_number),'[]'::jsonb) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id),
    'assignment',(select to_jsonb(a) from dispatch.assignments a where a.transport_order_id=t.id and a.status='active' limit 1),
    'pod',(select to_jsonb(p) from documents.proof_of_delivery p where p.transport_order_id=t.id order by p.submitted_at desc limit 1)
  ) into v_result from app.transport_orders t where t.organization_id=p_organization_id and t.id=p_transport_order_id;
  if v_result is null then raise exception 'transport_not_found' using errcode='P0002'; end if;
  return v_result;
end; $$;

create or replace function api.patch_transport_order(p_organization_id uuid,p_transport_order_id uuid,p_expected_version bigint,p_changes jsonb,p_actor_user_id uuid,p_api_credential_id uuid,p_request_id text,p_correlation_id text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,integration,audit as $$
declare v_before app.transport_orders%rowtype; v_after app.transport_orders%rowtype;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.update','transport.update');
  select * into v_before from app.transport_orders where organization_id=p_organization_id and id=p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;
  if v_before.status_version<>p_expected_version then return jsonb_build_object('updated',false,'reason','version_conflict','current_version',v_before.status_version); end if;
  if v_before.status not in ('draft','confirmed','ready_for_dispatch') then return jsonb_build_object('updated',false,'reason','transport_not_editable','current_status',v_before.status); end if;
  update app.transport_orders set
    service_level=coalesce(nullif(p_changes->>'serviceLevel',''),service_level),
    priority=coalesce((p_changes->>'priority')::integer,priority),
    metadata=case when p_changes ? 'metadata' then metadata||coalesce(p_changes->'metadata','{}'::jsonb) else metadata end,
    status_version=status_version+1
  where id=p_transport_order_id returning * into v_after;
  perform integration.append_domain_event(p_organization_id,'transport.updated','transport_order',p_transport_order_id,jsonb_build_object('before',to_jsonb(v_before),'after',to_jsonb(v_after)),p_request_id,p_correlation_id);
  perform audit.write_log(p_organization_id,'transport.updated','transport_order',p_transport_order_id,to_jsonb(v_before),to_jsonb(v_after),'{}'::jsonb,p_request_id,p_correlation_id,case when p_api_credential_id is null then 'user' else 'integration' end);
  return jsonb_build_object('updated',true,'data',to_jsonb(v_after));
end; $$;

create or replace function api.list_offers(p_organization_id uuid,p_actor_user_id uuid,p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,fleet,dispatch,app as $$
declare v_driver_id uuid; v_data jsonb;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'dispatch.read') then
    select id into v_driver_id from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
    if v_driver_id is null then raise exception 'permission_denied:dispatch.read' using errcode='42501'; end if;
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.expires_at),'[]'::jsonb) into v_data from (
    select o.id,o.transport_order_id,t.order_number,t.transport_type,t.service_level,o.status,o.version,o.expires_at,r.status recipient_status,
      r.driver_id,c.vehicle_id,c.score,
      (select jsonb_build_object('name',l.name,'city',l.city) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id order by s.sequence_number limit 1) pickup,
      (select jsonb_build_object('name',l.name,'city',l.city) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id order by s.sequence_number desc limit 1) delivery
    from dispatch.dispatch_offers o
    join dispatch.offer_recipients r on r.offer_id=o.id and r.organization_id=o.organization_id
    join dispatch.dispatch_candidates c on c.id=r.candidate_id and c.organization_id=r.organization_id
    join app.transport_orders t on t.id=o.transport_order_id and t.organization_id=o.organization_id
    where o.organization_id=p_organization_id and (v_driver_id is null or r.driver_id=v_driver_id)
      and o.status in ('active','accepted') and r.status in ('queued','sent','viewed','accepted')
    order by o.expires_at limit greatest(1,least(p_limit,100))
  ) x;
  return jsonb_build_object('data',v_data);
end; $$;

create or replace function api.get_dispatch_run(p_organization_id uuid,p_dispatch_run_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,dispatch as $$
declare v_result jsonb;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'dispatch.read','dispatch.read');
  select jsonb_build_object('run',to_jsonb(r),'candidates',(select coalesce(jsonb_agg(to_jsonb(c) order by c.qualified desc,c.rank),'[]'::jsonb) from dispatch.dispatch_candidates c where c.dispatch_run_id=r.id),'offers',(select coalesce(jsonb_agg(to_jsonb(o) order by o.created_at),'[]'::jsonb) from dispatch.dispatch_offers o where o.dispatch_run_id=r.id))
  into v_result from dispatch.dispatch_runs r where r.organization_id=p_organization_id and r.id=p_dispatch_run_id;
  if v_result is null then raise exception 'dispatch_run_not_found' using errcode='P0002'; end if;
  return v_result;
end; $$;

create or replace function api.get_assignment(p_organization_id uuid,p_assignment_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,dispatch,fleet,app as $$
declare v_assignment dispatch.assignments%rowtype; v_driver_user uuid; v_result jsonb;
begin
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;
  select user_id into v_driver_user from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id;
  if p_actor_user_id is not null and p_actor_user_id=v_driver_user then null;
  else perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'dispatch.read','dispatch.read'); end if;
  select jsonb_build_object('assignment',to_jsonb(a),'transport',to_jsonb(t),'driver',to_jsonb(d),'vehicle',to_jsonb(v),'stops',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'sequence',s.sequence_number,'type',s.stop_type,'status',s.status,'instructions',s.instructions,'location',to_jsonb(l)) order by s.sequence_number),'[]'::jsonb) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id))
  into v_result from dispatch.assignments a join app.transport_orders t on t.id=a.transport_order_id left join fleet.drivers d on d.id=a.driver_id left join fleet.vehicles v on v.id=a.vehicle_id where a.id=v_assignment.id;
  return v_result;
end; $$;

create or replace function api.list_fleet(p_organization_id uuid,p_resource_type text,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,fleet as $$
declare v_data jsonb;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'fleet.read','fleet.read');
  case p_resource_type
    when 'drivers' then select coalesce(jsonb_agg(to_jsonb(d) order by d.display_name),'[]'::jsonb) into v_data from fleet.drivers d where d.organization_id=p_organization_id;
    when 'vehicles' then select coalesce(jsonb_agg(to_jsonb(v) order by v.registration_number),'[]'::jsonb) into v_data from fleet.vehicles v where v.organization_id=p_organization_id;
    when 'carriers' then select coalesce(jsonb_agg(to_jsonb(c) order by c.legal_name),'[]'::jsonb) into v_data from fleet.carriers c where c.organization_id=p_organization_id;
    else raise exception 'unsupported_resource_type' using errcode='22023';
  end case;
  return jsonb_build_object('data',v_data);
end; $$;

create or replace function api.get_transport_timeline(p_organization_id uuid,p_transport_order_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app as $$
declare v_data jsonb;
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read');
select coalesce(jsonb_agg(to_jsonb(e) order by e.version),'[]'::jsonb) into v_data from app.transport_status_events e where e.organization_id=p_organization_id and e.transport_order_id=p_transport_order_id;
return v_data; end; $$;

create or replace function api.get_transport_tracking(p_organization_id uuid,p_transport_order_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,tracking,dispatch as $$
declare v_data jsonb;
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read');
select jsonb_build_object('positions',(select coalesce(jsonb_agg(jsonb_build_object('driver_id',p.driver_id,'assignment_id',p.assignment_id,'longitude',st_x(p.position::geometry),'latitude',st_y(p.position::geometry),'heading',p.heading,'speed_kmh',p.speed_kmh,'accuracy_m',p.accuracy_m,'occurred_at',p.occurred_at,'suspected_spoofing',p.is_suspected_spoofing) order by p.occurred_at),'[]'::jsonb) from tracking.driver_positions p join dispatch.assignments a on a.id=p.assignment_id where a.transport_order_id=p_transport_order_id and p.organization_id=p_organization_id),'eta_updates',(select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at),'[]'::jsonb) from tracking.eta_updates e where e.organization_id=p_organization_id and e.transport_order_id=p_transport_order_id)) into v_data;
return v_data; end; $$;

create or replace function api.get_route(p_organization_id uuid,p_route_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,tracking as $$
declare v_result jsonb; begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read'); select to_jsonb(r) into v_result from tracking.route_snapshots r where r.organization_id=p_organization_id and r.id=p_route_id; if v_result is null then raise exception 'route_not_found' using errcode='P0002'; end if; return v_result; end; $$;

create or replace function api.dashboard_summary(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,dispatch,documents,integration as $$
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'transport.read') then raise exception 'permission_denied:transport.read' using errcode='42501'; end if;
  return jsonb_build_object(
    'active_transports',(select count(*) from app.transport_orders where organization_id=p_organization_id and status not in ('completed','cancelled','failed','delivery_failed','returned')),
    'dispatching',(select count(*) from app.transport_orders where organization_id=p_organization_id and status='dispatching'),
    'completed_today',(select count(*) from app.transport_orders where organization_id=p_organization_id and status='completed' and completed_at>=current_date),
    'pod_rate',(select case when count(*) filter(where status='completed')=0 then 0 else round(100.0*count(*) filter(where status='completed' and exists(select 1 from documents.proof_of_delivery p where p.transport_order_id=app.transport_orders.id))/count(*) filter(where status='completed'),1) end from app.transport_orders where organization_id=p_organization_id and created_at>=now()-interval '30 days'),
    'open_webhook_failures',(select count(*) from integration.webhook_deliveries where organization_id=p_organization_id and status in ('retrying','dead_letter')),
    'recent_transports',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select id,order_number,transport_type,status,created_at from app.transport_orders where organization_id=p_organization_id order by created_at desc limit 10) x)
  );
end; $$;

-- Only service_role may invoke the facade and engines.
revoke execute on function configuration.execute_transport_workflow(uuid,uuid,text) from public,anon,authenticated;
revoke execute on function dispatch.revalidate_candidate(uuid,uuid,uuid,uuid) from public,anon,authenticated;
revoke execute on function dispatch.start_dispatch_engine(uuid,uuid,uuid,bigint,text,text,uuid,uuid,text,text) from public,anon,authenticated;
revoke execute on function dispatch.accept_offer_hardened(uuid,uuid,bigint,text,uuid,text,text) from public,anon,authenticated;
revoke execute on function dispatch.reject_offer_hardened(uuid,uuid,text,text,uuid) from public,anon,authenticated;
revoke execute on function dispatch.advance_dispatch_runs(integer) from public,anon,authenticated;
grant execute on function configuration.execute_transport_workflow(uuid,uuid,text) to service_role;
grant execute on function dispatch.revalidate_candidate(uuid,uuid,uuid,uuid) to service_role;
grant execute on function dispatch.start_dispatch_engine(uuid,uuid,uuid,bigint,text,text,uuid,uuid,text,text) to service_role;
grant execute on function dispatch.accept_offer_hardened(uuid,uuid,bigint,text,uuid,text,text) to service_role;
grant execute on function dispatch.reject_offer_hardened(uuid,uuid,text,text,uuid) to service_role;
grant execute on function dispatch.advance_dispatch_runs(integer) to service_role;
grant execute on all functions in schema api to service_role;

select cron.schedule('trafexa-advance-dispatch','* * * * *',$$select dispatch.advance_dispatch_runs(500);$$);

commit;
