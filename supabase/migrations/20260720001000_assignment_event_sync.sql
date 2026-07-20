begin;

create or replace function dispatch.submit_assignment_event(
  p_assignment_id uuid,
  p_event_type text,
  p_client_event_id text,
  p_device_id text,
  p_sequence_number bigint,
  p_occurred_at_device timestamptz,
  p_payload_version integer,
  p_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, dispatch, app, fleet, tracking, documents, integration, audit
as $$
declare
  v_assignment dispatch.assignments%rowtype;
  v_transport app.transport_orders%rowtype;
  v_driver fleet.drivers%rowtype;
  v_existing tracking.tracking_events%rowtype;
  v_to_status app.transport_status;
  v_next_version bigint;
  v_max_sequence bigint;
  v_reason text;
  v_tracking_event_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication_required' using errcode = '28000';
  end if;
  if p_client_event_id is null or length(p_client_event_id) < 8 then
    raise exception 'client_event_id_required' using errcode = '22023';
  end if;
  if p_device_id is null or length(p_device_id) < 3 then
    raise exception 'device_id_required' using errcode = '22023';
  end if;
  if p_sequence_number <= 0 or p_payload_version <= 0 then
    raise exception 'invalid_offline_event_sequence_or_version' using errcode = '22023';
  end if;

  select * into v_assignment
  from dispatch.assignments
  where id = p_assignment_id
  for update;
  if not found then
    return jsonb_build_object('accepted', false, 'reason', 'assignment_not_found');
  end if;

  select * into v_driver
  from fleet.drivers
  where organization_id = v_assignment.organization_id
    and id = v_assignment.driver_id
    and user_id = auth.uid()
    and status = 'active';
  if not found then
    raise exception 'assignment_not_owned_by_driver' using errcode = '42501';
  end if;

  select * into v_existing
  from tracking.tracking_events
  where organization_id = v_assignment.organization_id
    and device_id = p_device_id
    and client_event_id = p_client_event_id;
  if found then
    return jsonb_build_object(
      'accepted', v_existing.sync_status in ('accepted','duplicate'),
      'reason', case when v_existing.sync_status in ('accepted','duplicate') then null else coalesce(v_existing.payload->>'rejection_reason','previously_rejected') end,
      'duplicate', true,
      'tracking_event_id', v_existing.id
    );
  end if;

  if v_assignment.status <> 'active' then
    insert into tracking.tracking_events(
      organization_id, transport_order_id, assignment_id, event_type, client_event_id,
      device_id, sequence_number, occurred_at_device, payload_version, sync_status, payload
    ) values (
      v_assignment.organization_id, v_assignment.transport_order_id, v_assignment.id, p_event_type,
      p_client_event_id, p_device_id, p_sequence_number, p_occurred_at_device, p_payload_version,
      'rejected', coalesce(p_payload,'{}'::jsonb) || jsonb_build_object('rejection_reason','assignment_not_active')
    ) returning id into v_tracking_event_id;
    return jsonb_build_object('accepted',false,'reason','assignment_not_active','tracking_event_id',v_tracking_event_id);
  end if;

  select coalesce(max(sequence_number),0) into v_max_sequence
  from tracking.tracking_events
  where assignment_id = v_assignment.id
    and device_id = p_device_id
    and sync_status in ('accepted','duplicate');
  if p_sequence_number <= v_max_sequence then
    insert into tracking.tracking_events(
      organization_id, transport_order_id, assignment_id, event_type, client_event_id,
      device_id, sequence_number, occurred_at_device, payload_version, sync_status, payload
    ) values (
      v_assignment.organization_id, v_assignment.transport_order_id, v_assignment.id, p_event_type,
      p_client_event_id, p_device_id, p_sequence_number, p_occurred_at_device, p_payload_version,
      'rejected', coalesce(p_payload,'{}'::jsonb) || jsonb_build_object('rejection_reason','sequence_out_of_order','latest_sequence',v_max_sequence)
    ) returning id into v_tracking_event_id;
    return jsonb_build_object('accepted',false,'reason','sequence_out_of_order','latest_sequence',v_max_sequence,'tracking_event_id',v_tracking_event_id);
  end if;

  v_to_status := case p_event_type
    when 'en_route_to_pickup' then 'en_route_to_pickup'::app.transport_status
    when 'arrived_at_pickup' then 'arrived_at_pickup'::app.transport_status
    when 'loading' then 'loading'::app.transport_status
    when 'loaded' then 'loaded'::app.transport_status
    when 'en_route_to_delivery' then 'en_route_to_delivery'::app.transport_status
    when 'arrived_at_delivery' then 'arrived_at_delivery'::app.transport_status
    when 'unloading' then 'unloading'::app.transport_status
    when 'delivered' then 'delivered'::app.transport_status
    when 'proof_of_delivery_submitted' then 'proof_of_delivery_submitted'::app.transport_status
    when 'delivery_failed' then 'delivery_failed'::app.transport_status
    when 'returned' then 'returned'::app.transport_status
    when 'partially_completed' then 'partially_completed'::app.transport_status
    else null
  end;

  if v_to_status is null then
    insert into tracking.tracking_events(
      organization_id, transport_order_id, assignment_id, event_type, client_event_id,
      device_id, sequence_number, occurred_at_device, payload_version, sync_status, payload
    ) values (
      v_assignment.organization_id, v_assignment.transport_order_id, v_assignment.id, p_event_type,
      p_client_event_id, p_device_id, p_sequence_number, p_occurred_at_device, p_payload_version,
      'rejected', coalesce(p_payload,'{}'::jsonb) || jsonb_build_object('rejection_reason','unsupported_event_type')
    ) returning id into v_tracking_event_id;
    return jsonb_build_object('accepted',false,'reason','unsupported_event_type','tracking_event_id',v_tracking_event_id);
  end if;

  select * into v_transport
  from app.transport_orders
  where id = v_assignment.transport_order_id
  for update;
  if not found then
    raise exception 'transport_not_found';
  end if;

  if v_to_status = 'proof_of_delivery_submitted' and not exists (
    select 1 from documents.proof_of_delivery p
    where p.assignment_id = v_assignment.id and p.transport_order_id = v_transport.id
  ) then
    v_reason := 'proof_of_delivery_required';
  elsif not exists (
    select 1 from app.allowed_transport_transitions t
    where t.from_status = v_transport.status and t.to_status = v_to_status
  ) then
    v_reason := 'invalid_status_transition';
  end if;

  if v_reason is not null then
    insert into tracking.tracking_events(
      organization_id, transport_order_id, assignment_id, event_type, client_event_id,
      device_id, sequence_number, occurred_at_device, payload_version, sync_status, payload
    ) values (
      v_assignment.organization_id, v_assignment.transport_order_id, v_assignment.id, p_event_type,
      p_client_event_id, p_device_id, p_sequence_number, p_occurred_at_device, p_payload_version,
      'rejected', coalesce(p_payload,'{}'::jsonb) || jsonb_build_object('rejection_reason',v_reason,'current_status',v_transport.status)
    ) returning id into v_tracking_event_id;
    return jsonb_build_object('accepted',false,'reason',v_reason,'current_status',v_transport.status,'tracking_event_id',v_tracking_event_id);
  end if;

  insert into tracking.tracking_events(
    organization_id, transport_order_id, assignment_id, event_type, client_event_id,
    device_id, sequence_number, occurred_at_device, payload_version, sync_status, payload
  ) values (
    v_assignment.organization_id, v_assignment.transport_order_id, v_assignment.id, p_event_type,
    p_client_event_id, p_device_id, p_sequence_number, p_occurred_at_device, p_payload_version,
    'accepted', coalesce(p_payload,'{}'::jsonb)
  ) returning id into v_tracking_event_id;

  v_next_version := v_transport.status_version + 1;
  update app.transport_orders
  set status = v_to_status,
      status_version = v_next_version
  where id = v_transport.id;

  insert into app.transport_status_events(
    organization_id, transport_order_id, from_status, to_status, version, actor_user_id,
    actor_type, source, payload, occurred_at, received_at
  ) values (
    v_transport.organization_id, v_transport.id, v_transport.status, v_to_status, v_next_version,
    auth.uid(), 'driver', 'mobile_offline_sync',
    jsonb_build_object('assignment_id',v_assignment.id,'tracking_event_id',v_tracking_event_id,'client_event_id',p_client_event_id),
    p_occurred_at_device, now()
  );

  perform integration.append_domain_event(
    v_transport.organization_id,
    'transport.status_changed',
    'transport_order',
    v_transport.id,
    jsonb_build_object('from',v_transport.status,'to',v_to_status,'version',v_next_version,'assignment_id',v_assignment.id,'client_event_id',p_client_event_id)
  );
  perform audit.write_log(
    v_transport.organization_id,
    'transport.status_changed',
    'transport_order',
    v_transport.id,
    jsonb_build_object('status',v_transport.status,'version',v_transport.status_version),
    jsonb_build_object('status',v_to_status,'version',v_next_version),
    jsonb_build_object('source','mobile_offline_sync','assignment_id',v_assignment.id,'client_event_id',p_client_event_id)
  );

  return jsonb_build_object(
    'accepted', true,
    'reason', null,
    'duplicate', false,
    'tracking_event_id', v_tracking_event_id,
    'status', v_to_status,
    'status_version', v_next_version
  );
exception
  when unique_violation then
    select * into v_existing
    from tracking.tracking_events
    where organization_id = v_assignment.organization_id
      and device_id = p_device_id
      and client_event_id = p_client_event_id;
    return jsonb_build_object(
      'accepted', v_existing.sync_status in ('accepted','duplicate'),
      'reason', case when v_existing.sync_status in ('accepted','duplicate') then null else coalesce(v_existing.payload->>'rejection_reason','previously_rejected') end,
      'duplicate', true,
      'tracking_event_id', v_existing.id
    );
end;
$$;

grant execute on function dispatch.submit_assignment_event(uuid,text,text,text,bigint,timestamptz,integer,jsonb) to authenticated, service_role;

-- Status writes must pass through the RPC above, never direct table inserts.
drop policy if exists tracking_events_insert on tracking.tracking_events;
revoke insert on tracking.tracking_events from authenticated;

commit;
