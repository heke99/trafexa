begin;

-- P0 canonical runtime repair. This migration intentionally supersedes broken
-- facade overloads without rewriting any previously applied migration.

-- ---------------------------------------------------------------------------
-- Onboarding order and readiness evidence
-- ---------------------------------------------------------------------------
alter table configuration.organization_onboarding_steps
  add column if not exists step_order integer;

update configuration.organization_onboarding_steps
set step_order = case step_key
  when 'company' then 1
  when 'locale_region' then 2
  when 'operations' then 3
  when 'workflows' then 4
  when 'dispatch' then 5
  when 'integrations' then 6
  when 'communications' then 7
  when 'resources' then 8
  when 'activation_test' then 9
end
where step_order is null;

alter table configuration.organization_onboarding_steps
  alter column step_order set not null;

create unique index if not exists organization_onboarding_steps_order_uidx
  on configuration.organization_onboarding_steps(organization_id, step_order);

create table if not exists configuration.organization_readiness_evidence (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  readiness_version integer not null,
  ready boolean not null,
  blockers jsonb not null default '[]'::jsonb,
  checks jsonb not null default '{}'::jsonb,
  checked_by uuid references auth.users(id) on delete set null,
  checked_at timestamptz not null default now(),
  unique (organization_id, readiness_version)
);

-- ---------------------------------------------------------------------------
-- Stop-aware assignment events and POD verification
-- ---------------------------------------------------------------------------
alter table tracking.tracking_events add column if not exists stop_id uuid;
alter table tracking.tracking_events add column if not exists request_id text;
alter table tracking.tracking_events add column if not exists correlation_id text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'tracking_events_stop_tenant_fk'
  ) then
    alter table tracking.tracking_events
      add constraint tracking_events_stop_tenant_fk
      foreign key (organization_id, stop_id)
      references app.stops(organization_id, id)
      on delete no action;
  end if;
end $$;

alter table documents.proof_of_delivery
  add column if not exists verification_status text;
alter table documents.proof_of_delivery
  add column if not exists verified_at timestamptz;
alter table documents.proof_of_delivery
  add column if not exists verification_error_code text;

-- Legacy POD rows could only be created after clean documents under the prior
-- command, so preserve them as verified instead of silently regressing them.
update documents.proof_of_delivery
set verification_status='verified', verified_at=coalesce(verified_at,submitted_at)
where verification_status is null;
alter table documents.proof_of_delivery
  alter column verification_status set default 'pending_scan';
alter table documents.proof_of_delivery
  alter column verification_status set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'proof_of_delivery_verification_status_check'
  ) then
    alter table documents.proof_of_delivery
      add constraint proof_of_delivery_verification_status_check
      check (verification_status in ('pending_scan','verified','approved','rejected'));
  end if;
end $$;

create index if not exists proof_of_delivery_verification_idx
  on documents.proof_of_delivery(organization_id, verification_status, submitted_at desc);

-- ---------------------------------------------------------------------------
-- Canonical operational driver/vehicle binding. Dispatch must use a real
-- active combination rather than a driver x vehicle cross product.
-- ---------------------------------------------------------------------------
create table if not exists fleet.driver_vehicle_shifts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid not null,
  vehicle_id uuid not null,
  trailer_id uuid,
  carrier_id uuid,
  starts_at timestamptz not null,
  ends_at timestamptz,
  status text not null default 'scheduled' check (status in ('scheduled','active','completed','cancelled')),
  version bigint not null default 1,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id,id),
  check (ends_at is null or ends_at>starts_at),
  foreign key (organization_id,driver_id) references fleet.drivers(organization_id,id) on delete cascade,
  foreign key (organization_id,vehicle_id) references fleet.vehicles(organization_id,id) on delete cascade,
  foreign key (organization_id,trailer_id) references fleet.trailers(organization_id,id) on delete set null,
  foreign key (organization_id,carrier_id) references fleet.carriers(organization_id,id) on delete set null
);
create unique index if not exists driver_vehicle_shifts_one_active_driver_uidx
  on fleet.driver_vehicle_shifts(organization_id,driver_id)
  where status='active';
create unique index if not exists driver_vehicle_shifts_one_active_vehicle_uidx
  on fleet.driver_vehicle_shifts(organization_id,vehicle_id)
  where status='active';
create index if not exists driver_vehicle_shifts_active_window_idx
  on fleet.driver_vehicle_shifts(organization_id,status,starts_at,ends_at);
drop trigger if exists driver_vehicle_shifts_touch_updated_at on fleet.driver_vehicle_shifts;
create trigger driver_vehicle_shifts_touch_updated_at
  before update on fleet.driver_vehicle_shifts
  for each row execute function app.touch_updated_at();

create or replace function fleet.validate_driver_vehicle_shift()
returns trigger
language plpgsql
set search_path=pg_catalog,fleet
as $$
declare
  v_driver_carrier_id uuid;
  v_vehicle_carrier_id uuid;
  v_trailer_carrier_id uuid;
begin
  select carrier_id into v_driver_carrier_id
  from fleet.drivers
  where organization_id=new.organization_id and id=new.driver_id;
  if not found then raise exception 'driver_not_found' using errcode='23503'; end if;

  select carrier_id into v_vehicle_carrier_id
  from fleet.vehicles
  where organization_id=new.organization_id and id=new.vehicle_id;
  if not found then raise exception 'vehicle_not_found' using errcode='23503'; end if;

  if new.trailer_id is not null then
    select carrier_id into v_trailer_carrier_id
    from fleet.trailers
    where organization_id=new.organization_id and id=new.trailer_id;
    if not found then raise exception 'trailer_not_found' using errcode='23503'; end if;
  end if;

  new.carrier_id:=coalesce(new.carrier_id,v_driver_carrier_id,v_vehicle_carrier_id,v_trailer_carrier_id);
  if v_driver_carrier_id is distinct from new.carrier_id
     or v_vehicle_carrier_id is distinct from new.carrier_id
     or (new.trailer_id is not null and v_trailer_carrier_id is distinct from new.carrier_id) then
    raise exception 'resource_carrier_mismatch' using errcode='23514';
  end if;
  return new;
end;
$$;

drop trigger if exists driver_vehicle_shifts_validate_binding on fleet.driver_vehicle_shifts;
create trigger driver_vehicle_shifts_validate_binding
  before insert or update of organization_id,driver_id,vehicle_id,trailer_id,carrier_id
  on fleet.driver_vehicle_shifts
  for each row execute function fleet.validate_driver_vehicle_shift();

-- Every assignment creation path, including manual dispatch, must serialize on
-- the actual resources. This prevents a second active assignment from bypassing
-- the offer-acceptance wrapper.
create or replace function dispatch.validate_active_assignment_resources()
returns trigger
language plpgsql
set search_path=pg_catalog,fleet,dispatch
as $$
begin
  if new.status<>'active' then return new; end if;

  if new.driver_id is not null then
    perform 1 from fleet.drivers
    where organization_id=new.organization_id and id=new.driver_id
    for update;
    if not found then raise exception 'driver_not_found' using errcode='23503'; end if;
  end if;
  if new.vehicle_id is not null then
    perform 1 from fleet.vehicles
    where organization_id=new.organization_id and id=new.vehicle_id
    for update;
    if not found then raise exception 'vehicle_not_found' using errcode='23503'; end if;
  end if;

  if exists(
    select 1 from dispatch.assignments a
    where a.organization_id=new.organization_id
      and a.status='active'
      and a.id is distinct from new.id
      and (
        (new.driver_id is not null and a.driver_id=new.driver_id)
        or (new.vehicle_id is not null and a.vehicle_id=new.vehicle_id)
      )
  ) then
    raise exception 'resource_already_assigned' using errcode='23505';
  end if;
  return new;
end;
$$;

drop trigger if exists assignments_validate_active_resources on dispatch.assignments;
create trigger assignments_validate_active_resources
  before insert or update of status,driver_id,vehicle_id
  on dispatch.assignments
  for each row execute function dispatch.validate_active_assignment_resources();

-- Driver candidates may preserve their carrier lineage. The old constraint
-- incorrectly forced carrier_id to null whenever driver_id was present.
do $$
declare v_constraint record;
begin
  for v_constraint in
    select conname
    from pg_constraint
    where conrelid='dispatch.dispatch_candidates'::regclass
      and contype='c'
      and replace(pg_get_constraintdef(oid),' ','') like '%num_nonnulls(driver_id,carrier_id)=1%'
  loop
    execute format('alter table dispatch.dispatch_candidates drop constraint %I',v_constraint.conname);
  end loop;
end $$;
alter table dispatch.dispatch_candidates
  drop constraint if exists dispatch_candidates_driver_or_carrier_check;
alter table dispatch.dispatch_candidates
  add constraint dispatch_candidates_driver_or_carrier_check
  check (driver_id is not null or carrier_id is not null);

-- Multi-stop transports may need to return to another pickup or continue to a
-- later delivery after one stop has been completed.
insert into app.allowed_transport_transitions(from_status,to_status,required_permission,creates_invoice_basis) values
  ('loaded','en_route_to_pickup',null,false),
  ('delivered','en_route_to_pickup',null,false),
  ('delivered','en_route_to_delivery',null,false),
  ('partially_completed','en_route_to_pickup',null,false),
  ('partially_completed','en_route_to_delivery',null,false)
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Principal lifecycle enforcement
-- ---------------------------------------------------------------------------
create or replace function api.require_principal(
  p_organization_id uuid,
  p_actor_user_id uuid,
  p_api_credential_id uuid,
  p_permission text,
  p_scope text default null
)
returns void
language plpgsql
stable
security definer
set search_path = pg_catalog, app, integration
as $$
declare
  v_credential integration.api_credentials%rowtype;
  v_status app.organization_status;
begin
  if not app.is_service_role() then
    raise exception 'service_role_required' using errcode='42501';
  end if;
  if num_nonnulls(p_actor_user_id,p_api_credential_id)<>1 then
    raise exception 'exactly_one_principal_required' using errcode='22023';
  end if;

  select status into v_status
  from app.organizations
  where id=p_organization_id;
  if not found then raise exception 'organization_not_found' using errcode='P0002'; end if;
  if v_status='suspended' then raise exception 'tenant_suspended' using errcode='42501'; end if;
  if v_status='cancelled' then raise exception 'tenant_cancelled' using errcode='42501'; end if;

  if p_actor_user_id is not null then
    if not app.user_has_permission(p_actor_user_id,p_organization_id,p_permission) then
      raise exception 'permission_denied:%',p_permission using errcode='42501';
    end if;
    return;
  end if;

  select * into v_credential
  from integration.api_credentials
  where id=p_api_credential_id
    and organization_id=p_organization_id
    and status='active'
    and (expires_at is null or expires_at>now());
  if not found then raise exception 'api_credential_invalid' using errcode='42501'; end if;
  if p_scope is not null and not (p_scope=any(v_credential.scopes) or '*'=any(v_credential.scopes)) then
    raise exception 'scope_denied:%',p_scope using errcode='42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Canonical transport validation and transitions
-- ---------------------------------------------------------------------------
create or replace function api.validate_transport_order_command(
  p_organization_id uuid,
  p_transport_order_id uuid,
  p_actor_user_id uuid,
  p_api_credential_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,api,app,configuration
as $$
declare
  v_transport app.transport_orders%rowtype;
  v_errors jsonb:='[]'::jsonb;
  v_stop_count integer;
  v_distinct_sequences integer;
  v_min_sequence integer;
  v_max_sequence integer;
begin
  perform api.require_principal(
    p_organization_id,p_actor_user_id,p_api_credential_id,
    'transport.read','transport.read'
  );

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=p_transport_order_id;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;

  if not exists (
    select 1 from app.customers
    where organization_id=p_organization_id
      and id=v_transport.customer_id
      and status='active'
  ) then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','customer_not_active'));
  end if;

  if not exists (
    select 1 from app.stops
    where organization_id=p_organization_id
      and transport_order_id=p_transport_order_id
      and stop_type='pickup'
  ) then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','pickup_required'));
  end if;

  if not exists (
    select 1 from app.stops
    where organization_id=p_organization_id
      and transport_order_id=p_transport_order_id
      and stop_type='delivery'
  ) then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','delivery_required'));
  end if;

  select count(*),count(distinct sequence_number),min(sequence_number),max(sequence_number)
  into v_stop_count,v_distinct_sequences,v_min_sequence,v_max_sequence
  from app.stops
  where organization_id=p_organization_id and transport_order_id=p_transport_order_id;

  if v_stop_count<2 then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','at_least_two_stops_required'));
  end if;
  if v_stop_count<>v_distinct_sequences or v_min_sequence<>1 or v_max_sequence<>v_stop_count then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','stop_sequence_not_contiguous'));
  end if;
  if exists (
    select 1
    from app.stops s
    join app.locations l on l.organization_id=s.organization_id and l.id=s.location_id
    where s.organization_id=p_organization_id
      and s.transport_order_id=p_transport_order_id
      and (nullif(trim(l.timezone),'') is null or nullif(trim(l.address_line_1),'') is null or nullif(trim(l.city),'') is null)
  ) then
    v_errors:=v_errors||jsonb_build_array(jsonb_build_object('code','stop_location_incomplete'));
  end if;

  return jsonb_build_object(
    'valid',jsonb_array_length(v_errors)=0,
    'errors',v_errors,
    'transport_order_id',p_transport_order_id,
    'current_status',v_transport.status,
    'current_version',v_transport.status_version
  );
end;
$$;

create or replace function api.transition_transport_order_canonical(
  p_organization_id uuid,
  p_transport_order_id uuid,
  p_to_status app.transport_status,
  p_expected_version bigint,
  p_idempotency_key text,
  p_actor_user_id uuid,
  p_api_credential_id uuid,
  p_request_id text,
  p_correlation_id text,
  p_reason_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,integration,audit
as $$
declare
  v_existing integration.idempotency_records%rowtype;
  v_transport app.transport_orders%rowtype;
  v_transition app.allowed_transport_transitions%rowtype;
  v_hash text;
  v_scope text;
  v_response jsonb;
  v_next_version bigint;
begin
  perform api.require_principal(
    p_organization_id,p_actor_user_id,p_api_credential_id,
    case when p_to_status='cancelled' then 'transport.cancel' else 'transport.update' end,
    case when p_to_status='cancelled' then 'transport.cancel' else 'transport.update' end
  );
  if p_idempotency_key is null or length(p_idempotency_key)<8 then
    raise exception 'idempotency_key_required' using errcode='22023';
  end if;

  v_scope:='transport.transition:'||p_transport_order_id::text||':'||p_to_status::text;
  v_hash:=encode(digest(
    p_transport_order_id::text||':'||p_to_status::text||':'||p_expected_version::text||':'||coalesce(p_reason_code,''),
    'sha256'
  ),'hex');

  select * into v_existing
  from integration.idempotency_records
  where organization_id=p_organization_id
    and scope=v_scope
    and idempotency_key=p_idempotency_key
  for update;
  if found then
    if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
    raise exception 'idempotency_request_in_progress' using errcode='55P03';
  end if;

  insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
  values(p_organization_id,v_scope,p_idempotency_key,v_hash,now()+interval '60 seconds');

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=p_transport_order_id
  for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;

  if v_transport.status_version<>p_expected_version then
    v_response:=jsonb_build_object(
      'changed',false,'reason','version_conflict',
      'current_status',v_transport.status,'current_version',v_transport.status_version
    );
  else
    select * into v_transition
    from app.allowed_transport_transitions
    where from_status=v_transport.status and to_status=p_to_status;
    if not found then
      v_response:=jsonb_build_object(
        'changed',false,'reason','invalid_status_transition',
        'current_status',v_transport.status,'requested_status',p_to_status,
        'current_version',v_transport.status_version
      );
    else
      v_next_version:=v_transport.status_version+1;
      update app.transport_orders
      set status=p_to_status,
          status_version=v_next_version,
          completed_at=case when p_to_status='completed' then now() else completed_at end,
          cancelled_at=case when p_to_status='cancelled' then now() else cancelled_at end
      where id=v_transport.id;

      insert into app.transport_status_events(
        organization_id,transport_order_id,from_status,to_status,version,
        actor_user_id,actor_type,source,reason_code,payload,request_id,correlation_id
      ) values (
        p_organization_id,v_transport.id,v_transport.status,p_to_status,v_next_version,
        p_actor_user_id,case when p_api_credential_id is null then 'user' else 'integration' end,
        'api.command',p_reason_code,'{}'::jsonb,p_request_id,p_correlation_id
      );

      perform integration.append_domain_event(
        p_organization_id,'transport.status_changed','transport_order',v_transport.id,
        jsonb_build_object('from',v_transport.status,'to',p_to_status,'version',v_next_version),
        p_request_id,p_correlation_id
      );
      perform audit.write_log_as(
        p_organization_id,p_actor_user_id,p_api_credential_id,
        'transport.status_changed','transport_order',v_transport.id,
        jsonb_build_object('status',v_transport.status,'version',v_transport.status_version),
        jsonb_build_object('status',p_to_status,'version',v_next_version),
        jsonb_build_object('reason_code',p_reason_code),p_request_id,p_correlation_id
      );
      v_response:=jsonb_build_object('changed',true,'status',p_to_status,'version',v_next_version);
    end if;
  end if;

  update integration.idempotency_records
  set response_status=200,response_body=v_response,resource_id=p_transport_order_id,
      completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope=v_scope and idempotency_key=p_idempotency_key;
  return v_response;
end;
$$;

create or replace function api.confirm_transport_order_command(
  p_organization_id uuid,p_transport_order_id uuid,p_expected_version bigint,
  p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid,
  p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api
as $$
declare v_validation jsonb;
begin
  v_validation:=api.validate_transport_order_command(
    p_organization_id,p_transport_order_id,p_actor_user_id,p_api_credential_id
  );
  if not (v_validation->>'valid')::boolean then
    return jsonb_build_object('changed',false,'reason','validation_failed','validation',v_validation);
  end if;
  return api.transition_transport_order_canonical(
    p_organization_id,p_transport_order_id,'confirmed',p_expected_version,p_idempotency_key,
    p_actor_user_id,p_api_credential_id,p_request_id,p_correlation_id,null
  );
end;
$$;

create or replace function api.ready_transport_order_command(
  p_organization_id uuid,p_transport_order_id uuid,p_expected_version bigint,
  p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid,
  p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,configuration
as $$
declare
  v_validation jsonb;
  v_transport app.transport_orders%rowtype;
  v_workflow_version_id uuid;
  v_policy_version_id uuid;
begin
  v_validation:=api.validate_transport_order_command(
    p_organization_id,p_transport_order_id,p_actor_user_id,p_api_credential_id
  );
  if not (v_validation->>'valid')::boolean then
    return jsonb_build_object('changed',false,'reason','validation_failed','validation',v_validation);
  end if;

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=p_transport_order_id
  for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;
  if v_transport.status_version<>p_expected_version then
    return jsonb_build_object('changed',false,'reason','version_conflict','current_version',v_transport.status_version);
  end if;
  if v_transport.status<>'confirmed' then
    return jsonb_build_object('changed',false,'reason','invalid_status_transition','current_status',v_transport.status);
  end if;

  select wv.id into v_workflow_version_id
  from configuration.workflow_versions wv
  where wv.organization_id=p_organization_id
    and wv.state='published'
    and (v_transport.workflow_version_id is null or wv.id=v_transport.workflow_version_id)
  order by case when wv.id=v_transport.workflow_version_id then 0 else 1 end,wv.published_at desc nulls last,wv.version desc
  limit 1;
  if v_workflow_version_id is null then
    return jsonb_build_object('changed',false,'reason','published_workflow_required');
  end if;

  select dpv.id into v_policy_version_id
  from configuration.dispatch_policy_versions dpv
  where dpv.organization_id=p_organization_id
    and dpv.state='published'
    and (v_transport.dispatch_policy_version_id is null or dpv.id=v_transport.dispatch_policy_version_id)
  order by case when dpv.id=v_transport.dispatch_policy_version_id then 0 else 1 end,dpv.published_at desc nulls last,dpv.version desc
  limit 1;
  if v_policy_version_id is null then
    return jsonb_build_object('changed',false,'reason','published_dispatch_policy_required');
  end if;

  update app.transport_orders
  set workflow_version_id=v_workflow_version_id,
      dispatch_policy_version_id=v_policy_version_id
  where organization_id=p_organization_id and id=p_transport_order_id;

  return api.transition_transport_order_canonical(
    p_organization_id,p_transport_order_id,'ready_for_dispatch',p_expected_version,p_idempotency_key,
    p_actor_user_id,p_api_credential_id,p_request_id,p_correlation_id,null
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Replace dispatch engine candidate generation with active resource bindings.
-- ---------------------------------------------------------------------------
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
      select
        b.id binding_id,
        b.trailer_id,
        d.id driver_id,
        v.id vehicle_id,
        coalesce(b.carrier_id,d.carrier_id,v.carrier_id) carrier_id,
        coalesce((d.metadata->>'punctuality_rate')::numeric,0.8) punctuality,
        coalesce((d.metadata->>'acceptance_rate')::numeric,0.8) acceptance_rate,
        (
          coalesce((d.metadata->>'punctuality_rate')::numeric,0.8)*0.6
          + coalesce((d.metadata->>'acceptance_rate')::numeric,0.8)*0.4
        ) candidate_score
      from fleet.driver_vehicle_shifts b
      join fleet.drivers d
        on d.organization_id=b.organization_id and d.id=b.driver_id
      join fleet.vehicles v
        on v.organization_id=b.organization_id and v.id=b.vehicle_id
      join fleet.driver_availability da
        on da.organization_id=d.organization_id and da.driver_id=d.id
      where b.organization_id=p_organization_id
        and b.status='active'
        and b.starts_at<=now()
        and (b.ends_at is null or b.ends_at>now())
        and d.status='active'
        and v.status='active'
        and da.status='available'
        and da.available_from<=now()
        and (da.available_until is null or da.available_until>now())
        and not exists(
          select 1 from dispatch.assignments a
          where a.organization_id=b.organization_id
            and a.status='active'
            and (a.driver_id=d.id or a.vehicle_id=v.id)
        )
      order by candidate_score desc,d.id,v.id
    loop
      v_qualification:=dispatch.revalidate_candidate(p_organization_id,p_transport_order_id,v_candidate.driver_id,v_candidate.vehicle_id);
      if (v_qualification->>'qualified')::boolean then v_rank:=v_rank+1; end if;
      insert into dispatch.dispatch_candidates(
        organization_id,dispatch_run_id,driver_id,vehicle_id,carrier_id,qualified,qualification_results,score,ranking_breakdown,rank
      ) values (
        p_organization_id,v_run.id,v_candidate.driver_id,v_candidate.vehicle_id,v_candidate.carrier_id,
        (v_qualification->>'qualified')::boolean,v_qualification->'reasons',
        case when (v_qualification->>'qualified')::boolean then v_candidate.candidate_score else null end,
        jsonb_build_object(
          'punctuality',v_candidate.punctuality,
          'acceptance_rate',v_candidate.acceptance_rate,
          'binding_id',v_candidate.binding_id,
          'trailer_id',v_candidate.trailer_id
        ),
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

-- ---------------------------------------------------------------------------
-- Repair broken dispatch facade signatures
-- ---------------------------------------------------------------------------
drop function if exists api.start_dispatch_command(uuid,uuid,uuid,bigint,text,uuid,uuid,text,text);
create or replace function api.start_dispatch_command(
  p_organization_id uuid,p_transport_order_id uuid,p_policy_version_id uuid,p_expected_version bigint,
  p_idempotency_key text,p_payload_hash text,p_actor_user_id uuid,p_api_credential_id uuid,
  p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,configuration,dispatch
as $$
declare v_policy_version_id uuid;
begin
  perform api.require_principal(
    p_organization_id,p_actor_user_id,p_api_credential_id,
    'dispatch.manage','dispatch.manage'
  );
  v_policy_version_id:=p_policy_version_id;
  if v_policy_version_id is null then
    select coalesce(t.dispatch_policy_version_id,dpv.id)
    into v_policy_version_id
    from app.transport_orders t
    left join lateral (
      select id from configuration.dispatch_policy_versions
      where organization_id=p_organization_id and state='published'
      order by published_at desc nulls last,version desc limit 1
    ) dpv on true
    where t.organization_id=p_organization_id and t.id=p_transport_order_id;
  end if;
  if v_policy_version_id is null then
    raise exception 'published_dispatch_policy_required' using errcode='22023';
  end if;
  return dispatch.start_dispatch_engine(
    p_organization_id,p_transport_order_id,v_policy_version_id,p_expected_version,
    p_idempotency_key,p_payload_hash,p_actor_user_id,p_api_credential_id,
    p_request_id,p_correlation_id
  );
end;
$$;

drop function if exists api.accept_offer_command(uuid,uuid,bigint,text,uuid);
create or replace function api.accept_offer_command(
  p_organization_id uuid,p_offer_id uuid,p_expected_version bigint,p_device_request_id text,
  p_actor_user_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,fleet,dispatch
as $$
declare
  v_status app.organization_status;
  v_driver fleet.drivers%rowtype;
  v_candidate dispatch.dispatch_candidates%rowtype;
  v_binding fleet.driver_vehicle_shifts%rowtype;
  v_result jsonb;
begin
  select status into v_status from app.organizations where id=p_organization_id;
  if not found then raise exception 'organization_not_found' using errcode='P0002'; end if;
  if v_status='suspended' then raise exception 'tenant_suspended' using errcode='42501'; end if;
  if v_status='cancelled' then raise exception 'tenant_cancelled' using errcode='42501'; end if;

  select * into v_driver
  from fleet.drivers
  where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;

  select c.* into v_candidate
  from dispatch.offer_recipients r
  join dispatch.dispatch_offers o
    on o.organization_id=r.organization_id and o.id=r.offer_id
  join dispatch.dispatch_candidates c
    on c.organization_id=r.organization_id and c.id=r.candidate_id and c.dispatch_run_id=o.dispatch_run_id
  where r.organization_id=p_organization_id and r.offer_id=p_offer_id and r.driver_id=v_driver.id;
  if not found then raise exception 'offer_not_addressed_to_driver' using errcode='42501'; end if;

  select * into v_binding
  from fleet.driver_vehicle_shifts
  where organization_id=p_organization_id
    and id=nullif(v_candidate.ranking_breakdown->>'binding_id','')::uuid
    and driver_id=v_candidate.driver_id
    and vehicle_id=v_candidate.vehicle_id
    and status='active'
    and starts_at<=now()
    and (ends_at is null or ends_at>now())
  for update;
  if not found then
    return jsonb_build_object('accepted',false,'reason','resource_no_longer_qualified');
  end if;

  if exists(
    select 1 from dispatch.assignments
    where organization_id=p_organization_id and status='active'
      and (driver_id=v_binding.driver_id or vehicle_id=v_binding.vehicle_id)
  ) then
    return jsonb_build_object('accepted',false,'reason','resource_no_longer_qualified');
  end if;

  v_result:=dispatch.accept_offer_hardened(
    p_organization_id,p_offer_id,p_expected_version,p_device_request_id,
    p_actor_user_id,p_request_id,p_correlation_id
  );

  if coalesce((v_result->>'accepted')::boolean,false) and v_result ? 'assignment_id' then
    update dispatch.assignments
    set trailer_id=v_binding.trailer_id,
        carrier_id=coalesce(v_binding.carrier_id,v_candidate.carrier_id,v_driver.carrier_id)
    where organization_id=p_organization_id and id=(v_result->>'assignment_id')::uuid;
  end if;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Stop-aware, versioned assignment event command
-- ---------------------------------------------------------------------------
create or replace function dispatch.submit_assignment_event_canonical(
  p_organization_id uuid,
  p_assignment_id uuid,
  p_event_type text,
  p_client_event_id text,
  p_device_id text,
  p_sequence_number bigint,
  p_stop_id uuid,
  p_occurred_at_device timestamptz,
  p_expected_assignment_version bigint,
  p_payload_schema_version integer,
  p_payload jsonb,
  p_actor_user_id uuid,
  p_request_id text,
  p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,fleet,dispatch,tracking,documents,integration,audit
as $$
declare
  v_assignment dispatch.assignments%rowtype;
  v_driver fleet.drivers%rowtype;
  v_transport app.transport_orders%rowtype;
  v_stop app.stops%rowtype;
  v_existing tracking.tracking_events%rowtype;
  v_to_status app.transport_status;
  v_stop_status text;
  v_next_transport_version bigint;
  v_next_assignment_version bigint;
  v_event_id uuid;
  v_reason text;
  v_allowed_actions jsonb;
begin
  if p_actor_user_id is null then raise exception 'user_principal_required' using errcode='42501'; end if;
  if exists(select 1 from app.organizations where id=p_organization_id and status in ('suspended','cancelled')) then
    raise exception 'tenant_blocked' using errcode='42501';
  end if;

  select * into v_assignment
  from dispatch.assignments
  where organization_id=p_organization_id and id=p_assignment_id
  for update;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;

  select * into v_driver
  from fleet.drivers
  where organization_id=p_organization_id
    and id=v_assignment.driver_id
    and user_id=p_actor_user_id
    and status='active';
  if not found then raise exception 'assignment_not_owned_by_driver' using errcode='42501'; end if;

  if not exists(
    select 1 from tracking.device_registrations d
    where d.organization_id=p_organization_id
      and d.driver_id=v_driver.id
      and d.device_id=p_device_id
      and d.status='active'
  ) then raise exception 'registered_device_required' using errcode='42501'; end if;

  select * into v_existing
  from tracking.tracking_events
  where organization_id=p_organization_id
    and device_id=p_device_id
    and client_event_id=p_client_event_id;
  if found then
    return jsonb_build_object(
      'accepted',v_existing.sync_status in ('accepted','duplicate'),
      'duplicate',true,
      'reason',v_existing.payload->>'rejection_reason',
      'tracking_event_id',v_existing.id
    );
  end if;

  if v_assignment.status<>'active' then v_reason:='assignment_not_active'; end if;
  if v_reason is null and v_assignment.assignment_version<>p_expected_assignment_version then v_reason:='version_conflict'; end if;
  if v_reason is null and p_sequence_number<>coalesce((
    select max(sequence_number)
    from tracking.tracking_events
    where assignment_id=p_assignment_id
      and device_id=p_device_id
      and sync_status in ('accepted','duplicate')
  ),0)+1 then v_reason:='sequence_out_of_order'; end if;

  if p_event_type in (
    'en_route_to_pickup','arrived_at_pickup','loading','loaded',
    'en_route_to_delivery','arrived_at_delivery','unloading','delivered','delivery_failed'
  ) and p_stop_id is null then v_reason:='stop_id_required'; end if;

  if p_stop_id is not null then
    select * into v_stop
    from app.stops
    where organization_id=p_organization_id
      and id=p_stop_id
      and transport_order_id=v_assignment.transport_order_id
    for update;
    if not found then v_reason:='stop_not_found'; end if;
  end if;

  if v_reason is null then
    v_to_status:=case p_event_type
      when 'en_route_to_pickup' then 'en_route_to_pickup'::app.transport_status
      when 'arrived_at_pickup' then 'arrived_at_pickup'::app.transport_status
      when 'loading' then 'loading'::app.transport_status
      when 'loaded' then 'loaded'::app.transport_status
      when 'en_route_to_delivery' then 'en_route_to_delivery'::app.transport_status
      when 'arrived_at_delivery' then 'arrived_at_delivery'::app.transport_status
      when 'unloading' then 'unloading'::app.transport_status
      when 'delivered' then 'delivered'::app.transport_status
      when 'delivery_failed' then 'delivery_failed'::app.transport_status
      when 'returned' then 'returned'::app.transport_status
      when 'partially_completed' then 'partially_completed'::app.transport_status
      else null
    end;
    if v_to_status is null then v_reason:='unsupported_event_type'; end if;
  end if;

  if v_reason is null and p_stop_id is not null then
    if p_event_type in ('en_route_to_pickup','arrived_at_pickup','loading','loaded') and v_stop.stop_type<>'pickup' then
      v_reason:='pickup_stop_required';
    elsif p_event_type in ('en_route_to_delivery','arrived_at_delivery','unloading','delivered','delivery_failed') and v_stop.stop_type<>'delivery' then
      v_reason:='delivery_stop_required';
    end if;
  end if;

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=v_assignment.transport_order_id
  for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;

  if v_reason is null and not exists(
    select 1 from app.allowed_transport_transitions
    where from_status=v_transport.status and to_status=v_to_status
  ) then v_reason:='invalid_status_transition'; end if;

  insert into tracking.tracking_events(
    organization_id,transport_order_id,assignment_id,stop_id,event_type,
    client_event_id,device_id,sequence_number,occurred_at_device,payload_version,
    sync_status,payload,request_id,correlation_id
  ) values (
    p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_stop_id,p_event_type,
    p_client_event_id,p_device_id,p_sequence_number,p_occurred_at_device,p_payload_schema_version,
    case when v_reason is null then 'accepted' else 'rejected' end,
    coalesce(p_payload,'{}'::jsonb)||case when v_reason is null then '{}'::jsonb else jsonb_build_object('rejection_reason',v_reason) end,
    p_request_id,p_correlation_id
  ) returning id into v_event_id;

  if v_reason is not null then
    return jsonb_build_object(
      'accepted',false,'reason',v_reason,'tracking_event_id',v_event_id,
      'current_transport_status',v_transport.status,
      'current_transport_version',v_transport.status_version,
      'current_assignment_version',v_assignment.assignment_version
    );
  end if;

  if p_stop_id is not null then
    v_stop_status:=case p_event_type
      when 'en_route_to_pickup' then 'approaching'
      when 'en_route_to_delivery' then 'approaching'
      when 'arrived_at_pickup' then 'arrived'
      when 'arrived_at_delivery' then 'arrived'
      when 'loading' then 'in_service'
      when 'unloading' then 'in_service'
      when 'loaded' then 'completed'
      when 'delivered' then 'completed'
      when 'delivery_failed' then 'failed'
      else v_stop.status
    end;
    update app.stops
    set status=v_stop_status,
        actual_arrival_at=case when p_event_type in ('arrived_at_pickup','arrived_at_delivery') then coalesce(actual_arrival_at,p_occurred_at_device) else actual_arrival_at end,
        actual_departure_at=case when p_event_type in ('loaded','delivered') then coalesce(actual_departure_at,p_occurred_at_device) else actual_departure_at end
    where id=p_stop_id;
  end if;

  v_next_assignment_version:=v_assignment.assignment_version+1;
  update dispatch.assignments
  set assignment_version=v_next_assignment_version
  where id=v_assignment.id;

  v_next_transport_version:=v_transport.status_version+1;
  update app.transport_orders
  set status=v_to_status,status_version=v_next_transport_version
  where id=v_transport.id;

  insert into app.transport_status_events(
    organization_id,transport_order_id,from_status,to_status,version,actor_user_id,
    actor_type,source,payload,occurred_at,received_at,request_id,correlation_id
  ) values (
    p_organization_id,v_transport.id,v_transport.status,v_to_status,v_next_transport_version,p_actor_user_id,
    'driver','mobile_offline_sync',jsonb_build_object(
      'assignment_id',p_assignment_id,'stop_id',p_stop_id,
      'tracking_event_id',v_event_id,'client_event_id',p_client_event_id
    ),p_occurred_at_device,now(),p_request_id,p_correlation_id
  );

  perform integration.append_domain_event(
    p_organization_id,'transport.status_changed','transport_order',v_transport.id,
    jsonb_build_object(
      'from',v_transport.status,'to',v_to_status,'version',v_next_transport_version,
      'assignment_id',p_assignment_id,'assignment_version',v_next_assignment_version,
      'stop_id',p_stop_id,'client_event_id',p_client_event_id
    ),p_request_id,p_correlation_id
  );
  perform audit.write_log_as(
    p_organization_id,p_actor_user_id,null,'transport.status_changed','transport_order',v_transport.id,
    jsonb_build_object('status',v_transport.status,'version',v_transport.status_version),
    jsonb_build_object('status',v_to_status,'version',v_next_transport_version),
    jsonb_build_object('source','mobile_offline_sync','assignment_id',p_assignment_id,'stop_id',p_stop_id,'client_event_id',p_client_event_id),
    p_request_id,p_correlation_id
  );

  v_allowed_actions:=case v_stop_status
    when 'approaching' then jsonb_build_array(case when v_stop.stop_type='pickup' then 'arrived_at_pickup' else 'arrived_at_delivery' end)
    when 'arrived' then jsonb_build_array(case when v_stop.stop_type='pickup' then 'loading' else 'unloading' end)
    when 'in_service' then jsonb_build_array(case when v_stop.stop_type='pickup' then 'loaded' else 'delivered' end)
    else '[]'::jsonb
  end;

  return jsonb_build_object(
    'accepted',true,'duplicate',false,'tracking_event_id',v_event_id,
    'transport_status',v_to_status,'transport_version',v_next_transport_version,
    'assignment_version',v_next_assignment_version,
    'stop_id',p_stop_id,'stop_status',v_stop_status,'allowed_actions',v_allowed_actions
  );
end;
$$;

drop function if exists api.submit_assignment_event_command(uuid,uuid,text,text,bigint,timestamptz,integer,jsonb,uuid);
drop function if exists api.submit_assignment_event_command(uuid,uuid,text,text,text,bigint,timestamptz,integer,jsonb,uuid);
create or replace function api.submit_assignment_event_command(
  p_organization_id uuid,p_assignment_id uuid,p_event_type text,p_client_event_id text,
  p_device_id text,p_sequence_number bigint,p_stop_id uuid,p_occurred_at_device timestamptz,
  p_expected_assignment_version bigint,p_payload_schema_version integer,p_payload jsonb,
  p_actor_user_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,dispatch
as $$
begin
  return dispatch.submit_assignment_event_canonical(
    p_organization_id,p_assignment_id,p_event_type,p_client_event_id,p_device_id,
    p_sequence_number,p_stop_id,p_occurred_at_device,p_expected_assignment_version,
    p_payload_schema_version,p_payload,p_actor_user_id,p_request_id,p_correlation_id
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- POD may be submitted while scans are pending, but cannot complete the job.
-- ---------------------------------------------------------------------------
drop function if exists api.submit_proof_of_delivery(uuid,uuid,jsonb,uuid,text);
create or replace function api.submit_proof_of_delivery(
  p_organization_id uuid,p_assignment_id uuid,p_payload jsonb,
  p_actor_user_id uuid,p_idempotency_key text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,fleet,dispatch,documents,integration,audit,extensions,gis,public
as $$
declare
  v_assignment dispatch.assignments%rowtype;
  v_driver fleet.drivers%rowtype;
  v_transport app.transport_orders%rowtype;
  v_pod documents.proof_of_delivery%rowtype;
  v_existing integration.idempotency_records%rowtype;
  v_hash text:=encode(digest(p_payload::text,'sha256'),'hex');
  v_all_clean boolean:=true;
  v_has_infected boolean:=false;
  v_next bigint;
begin
  if p_idempotency_key is null or length(p_idempotency_key)<8 then
    raise exception 'idempotency_key_required' using errcode='22023';
  end if;
  select * into v_assignment
  from dispatch.assignments
  where organization_id=p_organization_id and id=p_assignment_id and status='active'
  for update;
  if not found then raise exception 'active_assignment_required' using errcode='42501'; end if;

  select * into v_driver
  from fleet.drivers
  where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id;
  if not found and not app.user_has_permission(p_actor_user_id,p_organization_id,'documents.manage') then
    raise exception 'assignment_not_owned_by_driver' using errcode='42501';
  end if;

  if not exists(
    select 1 from jsonb_array_elements_text(coalesce(p_payload->'documentIds','[]'::jsonb))
  ) then raise exception 'pod_document_required' using errcode='22023'; end if;

  if exists(
    with requested_documents as (
      select value::uuid as document_id
      from jsonb_array_elements_text(coalesce(p_payload->'documentIds','[]'::jsonb))
      union
      select nullif(p_payload->>'signatureDocumentId','')::uuid
      where nullif(p_payload->>'signatureDocumentId','') is not null
    )
    select 1 from requested_documents ids
    where not exists(
      select 1 from documents.document_records d
      where d.organization_id=p_organization_id
        and d.id=ids.document_id
        and d.assignment_id=p_assignment_id
    )
  ) then raise exception 'pod_document_not_owned_by_assignment' using errcode='42501'; end if;

  with requested_documents as (
    select value::uuid as document_id
    from jsonb_array_elements_text(coalesce(p_payload->'documentIds','[]'::jsonb))
    union
    select nullif(p_payload->>'signatureDocumentId','')::uuid
    where nullif(p_payload->>'signatureDocumentId','') is not null
  )
  select
    coalesce(bool_and(v.scan_status='clean'),false),
    coalesce(bool_or(v.scan_status in ('infected','quarantined')),false)
  into v_all_clean,v_has_infected
  from requested_documents ids
  join documents.document_records d
    on d.organization_id=p_organization_id and d.id=ids.document_id and d.assignment_id=p_assignment_id
  join documents.document_versions v
    on v.organization_id=d.organization_id and v.document_id=d.id and v.version=d.current_version;

  if v_has_infected then raise exception 'document_quarantined' using errcode='22023'; end if;

  select * into v_existing
  from integration.idempotency_records
  where organization_id=p_organization_id
    and scope='pod.submit:'||p_assignment_id::text
    and idempotency_key=p_idempotency_key
  for update;
  if found then
    if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
  else
    insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
    values(p_organization_id,'pod.submit:'||p_assignment_id::text,p_idempotency_key,v_hash,now()+interval '60 seconds');
  end if;

  insert into documents.proof_of_delivery(
    organization_id,transport_order_id,assignment_id,recipient_name,signature_document_id,
    delivered_at,delivery_position,barcode_value,exception_code,payload,submitted_by,
    verification_status,verified_at,verification_error_code
  ) values (
    p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_payload->>'recipientName',
    nullif(p_payload->>'signatureDocumentId','')::uuid,
    coalesce((p_payload->>'deliveredAt')::timestamptz,now()),
    case when p_payload ? 'longitude' and p_payload ? 'latitude'
      then st_setsrid(st_makepoint((p_payload->>'longitude')::double precision,(p_payload->>'latitude')::double precision),4326)::geography
      else null end,
    p_payload->>'barcodeValue',p_payload->>'exceptionCode',p_payload,p_actor_user_id,
    case when v_all_clean then 'verified' else 'pending_scan' end,
    case when v_all_clean then now() else null end,null
  )
  on conflict(transport_order_id) do update set
    recipient_name=excluded.recipient_name,
    signature_document_id=excluded.signature_document_id,
    delivered_at=excluded.delivered_at,
    delivery_position=excluded.delivery_position,
    barcode_value=excluded.barcode_value,
    exception_code=excluded.exception_code,
    payload=excluded.payload,
    submitted_by=excluded.submitted_by,
    submitted_at=now(),
    verification_status=excluded.verification_status,
    verified_at=excluded.verified_at,
    verification_error_code=null
  returning * into v_pod;

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=v_assignment.transport_order_id
  for update;

  if v_all_clean and v_transport.status in ('delivered','partially_completed') then
    v_next:=v_transport.status_version+1;
    update app.transport_orders
    set status='proof_of_delivery_submitted',status_version=v_next
    where id=v_transport.id;
    insert into app.transport_status_events(
      organization_id,transport_order_id,from_status,to_status,version,actor_user_id,
      actor_type,source,payload
    ) values (
      p_organization_id,v_transport.id,v_transport.status,'proof_of_delivery_submitted',v_next,
      p_actor_user_id,'driver','pod.verified',jsonb_build_object('proof_of_delivery_id',v_pod.id,'assignment_id',p_assignment_id)
    );
  end if;

  perform integration.append_domain_event(
    p_organization_id,'proof_of_delivery.created','proof_of_delivery',v_pod.id,
    jsonb_build_object(
      'transport_order_id',v_assignment.transport_order_id,
      'assignment_id',p_assignment_id,
      'verification_status',v_pod.verification_status
    )
  );
  perform audit.write_log_as(
    p_organization_id,p_actor_user_id,null,'proof_of_delivery.submitted','proof_of_delivery',v_pod.id,
    null,to_jsonb(v_pod),jsonb_build_object('verification_status',v_pod.verification_status)
  );

  update integration.idempotency_records
  set response_status=case when v_all_clean then 201 else 202 end,
      response_body=jsonb_build_object('data',to_jsonb(v_pod)),resource_id=v_pod.id,
      completed_at=now(),locked_until=null
  where organization_id=p_organization_id
    and scope='pod.submit:'||p_assignment_id::text
    and idempotency_key=p_idempotency_key;
  return jsonb_build_object('data',to_jsonb(v_pod));
end;
$$;

-- Event-driven completion is reused both by the document worker and by an
-- explicit retry endpoint.
create or replace function dispatch.complete_assignment_canonical(
  p_organization_id uuid,
  p_assignment_id uuid,
  p_expected_assignment_version bigint,
  p_actor_user_id uuid,
  p_api_credential_id uuid,
  p_request_id text,
  p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,fleet,dispatch,tracking,documents,billing,integration,audit
as $$
declare
  v_assignment dispatch.assignments%rowtype;
  v_transport app.transport_orders%rowtype;
  v_pod documents.proof_of_delivery%rowtype;
  v_is_driver boolean:=false;
  v_next_transport_version bigint;
  v_financials jsonb;
begin
  select * into v_assignment
  from dispatch.assignments
  where organization_id=p_organization_id and id=p_assignment_id
  for update;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;

  if p_actor_user_id is not null then
    select exists(
      select 1 from fleet.drivers d
      where d.organization_id=p_organization_id
        and d.id=v_assignment.driver_id
        and d.user_id=p_actor_user_id
    ) into v_is_driver;
  end if;
  if not v_is_driver then
    perform api.require_principal(
      p_organization_id,p_actor_user_id,p_api_credential_id,
      'transport.update','transport.update'
    );
  elsif exists(select 1 from app.organizations where id=p_organization_id and status in ('suspended','cancelled')) then
    raise exception 'tenant_blocked' using errcode='42501';
  end if;

  if v_assignment.status='completed' then
    return jsonb_build_object('completed',true,'duplicate',true,'assignment_id',v_assignment.id,'assignment_version',v_assignment.assignment_version);
  end if;
  if v_assignment.status<>'active' then
    return jsonb_build_object('completed',false,'reason','assignment_not_active','current_status',v_assignment.status);
  end if;
  if v_assignment.assignment_version<>p_expected_assignment_version then
    return jsonb_build_object('completed',false,'reason','version_conflict','current_version',v_assignment.assignment_version);
  end if;
  if exists(
    select 1 from app.stops
    where organization_id=p_organization_id
      and transport_order_id=v_assignment.transport_order_id
      and status not in ('completed','skipped')
  ) then
    return jsonb_build_object('completed',false,'reason','stops_not_completed');
  end if;

  select * into v_pod
  from documents.proof_of_delivery
  where organization_id=p_organization_id
    and assignment_id=p_assignment_id
    and verification_status in ('verified','approved')
  order by submitted_at desc limit 1;
  if not found then
    return jsonb_build_object('completed',false,'reason','pod_not_verified');
  end if;

  select * into v_transport
  from app.transport_orders
  where organization_id=p_organization_id and id=v_assignment.transport_order_id
  for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;

  if not exists(
    select 1 from app.allowed_transport_transitions
    where from_status=v_transport.status and to_status='completed'
  ) then
    return jsonb_build_object('completed',false,'reason','transport_not_completable','current_status',v_transport.status);
  end if;

  update dispatch.assignments
  set status='completed',completed_at=now(),assignment_version=assignment_version+1
  where id=v_assignment.id
  returning * into v_assignment;

  update tracking.tracking_sessions
  set status='ended',ended_at=now()
  where organization_id=p_organization_id and assignment_id=p_assignment_id and status='active';

  update fleet.driver_availability
  set status='available',available_from=now(),available_until=null,updated_at=now()
  where organization_id=p_organization_id and driver_id=v_assignment.driver_id;

  v_next_transport_version:=v_transport.status_version+1;
  update app.transport_orders
  set status='completed',status_version=v_next_transport_version,completed_at=now()
  where id=v_transport.id;

  insert into app.transport_status_events(
    organization_id,transport_order_id,from_status,to_status,version,actor_user_id,
    actor_type,source,payload,request_id,correlation_id
  ) values (
    p_organization_id,v_transport.id,v_transport.status,'completed',v_next_transport_version,
    p_actor_user_id,case when p_api_credential_id is null then 'user' else 'integration' end,
    'assignment.complete',jsonb_build_object('assignment_id',p_assignment_id,'proof_of_delivery_id',v_pod.id),
    p_request_id,p_correlation_id
  );

  perform integration.append_domain_event(
    p_organization_id,'assignment.completed','assignment',p_assignment_id,
    jsonb_build_object('transport_order_id',v_transport.id,'assignment_version',v_assignment.assignment_version),
    p_request_id,p_correlation_id
  );
  perform integration.append_domain_event(
    p_organization_id,'transport.completed','transport_order',v_transport.id,
    jsonb_build_object('assignment_id',p_assignment_id,'version',v_next_transport_version),
    p_request_id,p_correlation_id
  );
  perform audit.write_log_as(
    p_organization_id,p_actor_user_id,p_api_credential_id,
    'assignment.completed','assignment',p_assignment_id,null,to_jsonb(v_assignment),
    jsonb_build_object('transport_order_id',v_transport.id),p_request_id,p_correlation_id
  );

  perform pgmq.send(
    'billing_calculations',
    jsonb_build_object(
      'organization_id',p_organization_id,
      'transport_order_id',v_transport.id,
      'trigger_event','transport.completed',
      'request_id',p_request_id,
      'correlation_id',p_correlation_id
    )
  );
  v_financials:=jsonb_build_object('queued',true,'queue','billing_calculations');
  return jsonb_build_object(
    'completed',true,'assignment_id',p_assignment_id,
    'assignment_version',v_assignment.assignment_version,
    'transport_order_id',v_transport.id,'transport_status','completed',
    'transport_version',v_next_transport_version,'financials',v_financials
  );
end;
$$;

create or replace function api.complete_assignment_command(
  p_organization_id uuid,p_assignment_id uuid,p_expected_assignment_version bigint,
  p_actor_user_id uuid,p_api_credential_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,dispatch
as $$
begin
  return dispatch.complete_assignment_canonical(
    p_organization_id,p_assignment_id,p_expected_assignment_version,
    p_actor_user_id,p_api_credential_id,p_request_id,p_correlation_id
  );
end;
$$;

create or replace function api.complete_transport_order_command(
  p_organization_id uuid,p_transport_order_id uuid,p_expected_version bigint,
  p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid,
  p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,dispatch,documents
as $$
declare v_assignment dispatch.assignments%rowtype;
begin
  select * into v_assignment
  from dispatch.assignments
  where organization_id=p_organization_id and transport_order_id=p_transport_order_id
  order by created_at desc limit 1;
  if v_assignment.id is null or v_assignment.status<>'completed' then
    return jsonb_build_object('changed',false,'reason','assignment_not_completed');
  end if;
  if not exists(
    select 1 from documents.proof_of_delivery
    where organization_id=p_organization_id
      and transport_order_id=p_transport_order_id
      and verification_status in ('verified','approved')
  ) then return jsonb_build_object('changed',false,'reason','pod_not_verified'); end if;
  return api.transition_transport_order_canonical(
    p_organization_id,p_transport_order_id,'completed',p_expected_version,p_idempotency_key,
    p_actor_user_id,p_api_credential_id,p_request_id,p_correlation_id,null
  );
end;
$$;

-- Document scan completion also promotes pending PODs and completes fully
-- satisfied assignments without requiring a fragile mobile race.
create or replace function api.complete_document_task(
  p_queue_message_id bigint,p_document_version_id uuid,p_clean boolean,p_error_code text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,dispatch,documents,tracking,billing,integration,pgmq
as $$
declare
  v_status documents.scan_status;
  v_document documents.document_records%rowtype;
  v_pod documents.proof_of_delivery%rowtype;
  v_assignment dispatch.assignments%rowtype;
  v_completion jsonb;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;

  update documents.document_versions
  set scan_status=case
        when p_clean then 'clean'::documents.scan_status
        when p_error_code='malware_detected' then 'infected'::documents.scan_status
        else 'failed'::documents.scan_status
      end,
      scan_error_code=p_error_code,scanned_at=now(),worker_id=null,lease_expires_at=null
  where id=p_document_version_id
  returning scan_status into v_status;
  if not found then raise exception 'document_version_not_found' using errcode='P0002'; end if;

  select d.* into v_document
  from documents.document_records d
  join documents.document_versions v on v.organization_id=d.organization_id and v.document_id=d.id
  where v.id=p_document_version_id;

  perform pgmq.archive('document_processing',p_queue_message_id);

  if v_document.assignment_id is not null then
    for v_pod in
      select p.*
      from documents.proof_of_delivery p
      where p.organization_id=v_document.organization_id
        and p.assignment_id=v_document.assignment_id
        and (
          coalesce(p.payload->'documentIds','[]'::jsonb) ? v_document.id::text
          or p.signature_document_id=v_document.id
        )
      for update
    loop
      if v_status in ('infected','quarantined') then
        update documents.proof_of_delivery
        set verification_status='rejected',verification_error_code='document_infected',verified_at=null
        where id=v_pod.id;
      elsif v_status='failed' then
        update documents.proof_of_delivery
        set verification_status='pending_scan',verification_error_code=coalesce(p_error_code,'document_scan_failed'),verified_at=null
        where id=v_pod.id;
      elsif not exists(
        with requested_documents as (
          select value::uuid as document_id
          from jsonb_array_elements_text(coalesce(v_pod.payload->'documentIds','[]'::jsonb))
          union
          select v_pod.signature_document_id
          where v_pod.signature_document_id is not null
        )
        select 1
        from requested_documents ids
        join documents.document_records d on d.organization_id=v_pod.organization_id and d.id=ids.document_id
        join documents.document_versions dv on dv.organization_id=d.organization_id and dv.document_id=d.id and dv.version=d.current_version
        where dv.scan_status<>'clean'
      ) then
        update documents.proof_of_delivery
        set verification_status='verified',verification_error_code=null,verified_at=now()
        where id=v_pod.id;

        select * into v_assignment
        from dispatch.assignments
        where organization_id=v_pod.organization_id and id=v_pod.assignment_id
        for update;
        if v_assignment.status='active' and not exists(
          select 1 from app.stops
          where organization_id=v_pod.organization_id
            and transport_order_id=v_pod.transport_order_id
            and status not in ('completed','skipped')
        ) then
          v_completion:=dispatch.complete_assignment_canonical(
            v_pod.organization_id,v_pod.assignment_id,v_assignment.assignment_version,
            v_pod.submitted_by,null,null,null
          );
        end if;
      end if;
    end loop;
  end if;

  return jsonb_build_object('scan_status',v_status,'completion',v_completion);
end;
$$;

-- Include assignment_version so the mobile client can use optimistic locking.
create or replace function api.get_driver_home(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,fleet,dispatch
as $$
declare
  v_driver fleet.drivers%rowtype;
  v_availability fleet.driver_availability%rowtype;
  v_assignment jsonb;
  v_offer_count bigint;
begin
  if exists(select 1 from app.organizations where id=p_organization_id and status in ('suspended','cancelled')) then
    raise exception 'tenant_blocked' using errcode='42501';
  end if;
  select * into v_driver
  from fleet.drivers
  where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  select * into v_availability
  from fleet.driver_availability
  where organization_id=p_organization_id and driver_id=v_driver.id;

  select jsonb_build_object(
    'id',a.id,'transport_order_id',a.transport_order_id,'status',a.status,
    'assignment_version',a.assignment_version,'accepted_at',a.accepted_at,
    'transport',jsonb_build_object(
      'id',t.id,'order_number',t.order_number,'transport_type',t.transport_type,
      'service_level',t.service_level,'status',t.status,'status_version',t.status_version
    ),
    'stops',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',s.id,'sequence',s.sequence_number,'type',s.stop_type,'status',s.status,
        'instructions',s.instructions,
        'location',jsonb_build_object(
          'name',l.name,'address_line_1',l.address_line_1,
          'postal_code',l.postal_code,'city',l.city,'country_code',l.country_code,'timezone',l.timezone
        )
      ) order by s.sequence_number),'[]'::jsonb)
      from app.stops s
      join app.locations l on l.id=s.location_id and l.organization_id=s.organization_id
      where s.organization_id=p_organization_id and s.transport_order_id=t.id
    )
  ) into v_assignment
  from dispatch.assignments a
  join app.transport_orders t on t.id=a.transport_order_id and t.organization_id=a.organization_id
  where a.organization_id=p_organization_id and a.driver_id=v_driver.id and a.status='active'
  order by a.accepted_at desc limit 1;

  select count(*) into v_offer_count
  from dispatch.offer_recipients r
  join dispatch.dispatch_offers o on o.id=r.offer_id and o.organization_id=r.organization_id
  where r.organization_id=p_organization_id and r.driver_id=v_driver.id
    and r.status in ('queued','sent','viewed') and o.status='active' and o.expires_at>now();

  return jsonb_build_object(
    'driver',jsonb_build_object('id',v_driver.id,'display_name',v_driver.display_name,'preferred_locale',v_driver.preferred_locale),
    'availability',case when v_availability.id is null then null else to_jsonb(v_availability) end,
    'active_assignment',v_assignment,'pending_offer_count',v_offer_count
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Readiness and activation must use actual canonical resources.
-- ---------------------------------------------------------------------------
create or replace function api.production_readiness(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,configuration,fleet,integration
as $$
declare
  v_blockers jsonb:='[]'::jsonb;
  v_checks jsonb;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then
    raise exception 'permission_denied:organization.manage' using errcode='42501';
  end if;

  if not exists(select 1 from app.organization_members where organization_id=p_organization_id and status='active') then
    v_blockers:=v_blockers||jsonb_build_array('no_active_members');
  end if;
  if not exists(select 1 from app.customers where organization_id=p_organization_id and status='active') then
    v_blockers:=v_blockers||jsonb_build_array('no_active_customer');
  end if;
  if not exists(select 1 from fleet.drivers where organization_id=p_organization_id and status='active') then
    v_blockers:=v_blockers||jsonb_build_array('no_active_driver');
  end if;
  if not exists(select 1 from fleet.vehicles where organization_id=p_organization_id and status='active') then
    v_blockers:=v_blockers||jsonb_build_array('no_active_vehicle');
  end if;
  if not exists(
    select 1 from fleet.driver_vehicle_shifts
    where organization_id=p_organization_id and status='active'
      and starts_at<=now() and (ends_at is null or ends_at>now())
  ) then
    v_blockers:=v_blockers||jsonb_build_array('no_active_driver_vehicle_binding');
  end if;
  if not exists(select 1 from configuration.workflow_versions where organization_id=p_organization_id and state='published') then
    v_blockers:=v_blockers||jsonb_build_array('no_published_workflow');
  end if;
  if not exists(select 1 from configuration.dispatch_policy_versions where organization_id=p_organization_id and state='published') then
    v_blockers:=v_blockers||jsonb_build_array('no_published_dispatch_policy');
  end if;
  if exists(
    select 1 from configuration.organization_onboarding_steps
    where organization_id=p_organization_id and status<>'complete'
  ) then
    v_blockers:=v_blockers||jsonb_build_array('onboarding_incomplete');
  end if;
  if not exists(select 1 from integration.worker_heartbeats) then
    v_blockers:=v_blockers||jsonb_build_array('worker_heartbeats_missing');
  elsif exists(
    select 1 from integration.worker_heartbeats
    where last_seen_at<now()-interval '10 minutes'
  ) then
    v_blockers:=v_blockers||jsonb_build_array('worker_heartbeat_stale');
  end if;

  v_checks:=jsonb_build_object(
    'active_members',(select count(*) from app.organization_members where organization_id=p_organization_id and status='active'),
    'active_customers',(select count(*) from app.customers where organization_id=p_organization_id and status='active'),
    'active_drivers',(select count(*) from fleet.drivers where organization_id=p_organization_id and status='active'),
    'active_vehicles',(select count(*) from fleet.vehicles where organization_id=p_organization_id and status='active'),
    'active_driver_vehicle_bindings',(select count(*) from fleet.driver_vehicle_shifts where organization_id=p_organization_id and status='active' and starts_at<=now() and (ends_at is null or ends_at>now())),
    'published_workflows',(select count(*) from configuration.workflow_versions where organization_id=p_organization_id and state='published'),
    'published_dispatch_policies',(select count(*) from configuration.dispatch_policy_versions where organization_id=p_organization_id and state='published')
  );

  return jsonb_build_object(
    'ready',jsonb_array_length(v_blockers)=0,
    'blockers',v_blockers,'checks',v_checks,'readiness_version',1,'checked_at',now()
  );
end;
$$;

-- Onboarding completion is derived from canonical resources. The payload is
-- only an input/summary and can never self-certify a production dependency.
create or replace function api.save_onboarding_step(
  p_organization_id uuid,p_step_key text,p_payload jsonb,p_mark_complete boolean,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,configuration,fleet,integration,documents,audit
as $$
declare
  v_complete boolean:=false;
  v_blockers jsonb:='[]'::jsonb;
  v_row configuration.organization_onboarding_steps%rowtype;
  v_locale text;
  v_timezone text;
  v_currency text;
  v_unit_name text;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then
    raise exception 'permission_denied:organization.manage' using errcode='42501';
  end if;
  if p_step_key not in ('company','locale_region','operations','workflows','dispatch','integrations','communications','resources','activation_test') then
    raise exception 'invalid_onboarding_step' using errcode='22023';
  end if;

  if p_step_key='company' then
    v_complete:=exists(
      select 1 from app.organizations
      where id=p_organization_id and nullif(trim(legal_name),'') is not null
        and country_code ~ '^[A-Z]{2}$' and currency_code ~ '^[A-Z]{3}$'
    );
    if not v_complete then v_blockers:=jsonb_build_array('company_profile_incomplete'); end if;

  elsif p_step_key='locale_region' then
    v_locale:=coalesce(nullif(p_payload->>'locale',''),'sv-SE');
    v_timezone:=coalesce(nullif(p_payload->>'timezone',''),'Europe/Stockholm');
    v_currency:=upper(coalesce(nullif(p_payload->>'currency',''),'SEK'));
    if v_locale !~ '^[A-Za-z]{2,3}-[A-Za-z]{2}$' then v_blockers:=v_blockers||jsonb_build_array('invalid_locale'); end if;
    if v_currency !~ '^[A-Z]{3}$' then v_blockers:=v_blockers||jsonb_build_array('invalid_currency'); end if;
    if not exists(select 1 from pg_timezone_names where name=v_timezone) then v_blockers:=v_blockers||jsonb_build_array('invalid_timezone'); end if;
    v_complete:=jsonb_array_length(v_blockers)=0;
    if v_complete then
      update app.organizations set default_locale=v_locale,timezone=v_timezone,currency_code=v_currency where id=p_organization_id;
    end if;

  elsif p_step_key='operations' then
    v_unit_name:=nullif(trim(p_payload->>'unitName'),'');
    if v_unit_name is not null and not exists(
      select 1 from app.organization_units
      where organization_id=p_organization_id and unit_type='depot' and lower(name)=lower(v_unit_name)
    ) then
      insert into app.organization_units(organization_id,unit_type,name,timezone)
      select p_organization_id,'depot',v_unit_name,timezone from app.organizations where id=p_organization_id;
    end if;
    v_complete:=exists(select 1 from app.organization_units where organization_id=p_organization_id and unit_type in ('company','region','depot','terminal'));
    if not v_complete then v_blockers:=jsonb_build_array('operational_unit_required'); end if;

  elsif p_step_key='workflows' then
    v_complete:=exists(select 1 from configuration.workflow_versions where organization_id=p_organization_id and state='published');
    if not v_complete then v_blockers:=jsonb_build_array('published_workflow_required'); end if;

  elsif p_step_key='dispatch' then
    v_complete:=exists(select 1 from configuration.dispatch_policy_versions where organization_id=p_organization_id and state='published');
    if not v_complete then v_blockers:=jsonb_build_array('published_dispatch_policy_required'); end if;

  elsif p_step_key='integrations' then
    v_complete:=exists(select 1 from integration.api_credentials where organization_id=p_organization_id and status='active')
      or exists(select 1 from integration.webhook_subscriptions where organization_id=p_organization_id and is_active);
    if not v_complete then v_blockers:=jsonb_build_array('verified_order_channel_required'); end if;

  elsif p_step_key='communications' then
    v_complete:=exists(select 1 from app.notification_templates where organization_id=p_organization_id and is_active);
    if not v_complete then v_blockers:=jsonb_build_array('active_notification_template_required'); end if;

  elsif p_step_key='resources' then
    v_complete:=exists(
      select 1 from fleet.driver_vehicle_shifts b
      join fleet.drivers d on d.organization_id=b.organization_id and d.id=b.driver_id and d.status='active'
      join fleet.vehicles v on v.organization_id=b.organization_id and v.id=b.vehicle_id and v.status='active'
      where b.organization_id=p_organization_id and b.status='active'
        and b.starts_at<=now() and (b.ends_at is null or b.ends_at>now())
    );
    if not v_complete then v_blockers:=jsonb_build_array('active_driver_vehicle_binding_required'); end if;

  elsif p_step_key='activation_test' then
    v_complete:=exists(
      select 1
      from app.transport_orders t
      join documents.proof_of_delivery pod on pod.organization_id=t.organization_id and pod.transport_order_id=t.id
      where t.organization_id=p_organization_id and t.status='completed'
        and coalesce(t.metadata->>'synthetic_onboarding_test','false')='true'
        and pod.verification_status in ('verified','approved')
    );
    if not v_complete then v_blockers:=jsonb_build_array('canonical_activation_test_required'); end if;
  end if;

  insert into configuration.organization_onboarding_steps(
    organization_id,step_key,payload,status,completed_by,completed_at,updated_at
  ) values (
    p_organization_id,p_step_key,
    coalesce(p_payload,'{}'::jsonb)||jsonb_build_object('blockers',v_blockers,'verified_at',now()),
    case when v_complete then 'complete' else 'blocked' end,
    case when v_complete then p_actor_user_id else null end,
    case when v_complete then now() else null end,now()
  )
  on conflict(organization_id,step_key) do update set
    payload=excluded.payload,status=excluded.status,completed_by=excluded.completed_by,
    completed_at=excluded.completed_at,updated_at=excluded.updated_at
  returning * into v_row;

  perform audit.write_log_as(
    p_organization_id,p_actor_user_id,null,'onboarding.step_verified','onboarding_step',null,
    null,to_jsonb(v_row),jsonb_build_object('step_key',p_step_key,'complete',v_complete,'blockers',v_blockers)
  );
  return to_jsonb(v_row)||jsonb_build_object('complete',v_complete,'blockers',v_blockers);
end;
$$;

create or replace function api.get_onboarding(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,configuration
as $$
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.read')
     and not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then
    raise exception 'permission_denied' using errcode='42501';
  end if;
  return jsonb_build_object(
    'steps',(
      select coalesce(jsonb_agg(to_jsonb(s) order by s.step_order),'[]'::jsonb)
      from configuration.organization_onboarding_steps s
      where s.organization_id=p_organization_id
    ),
    'organization_status',(select status from app.organizations where id=p_organization_id)
  );
end;
$$;

create or replace function api.activate_organization(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,configuration,audit,integration
as $$
declare
  v_readiness jsonb;
  v_version integer;
  v_org app.organizations%rowtype;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then
    raise exception 'permission_denied:organization.manage' using errcode='42501';
  end if;

  select * into v_org from app.organizations where id=p_organization_id for update;
  if not found then raise exception 'organization_not_found' using errcode='P0002'; end if;
  if v_org.status='active' then return jsonb_build_object('active',true,'duplicate',true,'organization_id',p_organization_id); end if;
  if v_org.status<>'trial' then raise exception 'organization_not_activatable' using errcode='P0001'; end if;

  v_readiness:=api.production_readiness(p_organization_id,p_actor_user_id);
  select coalesce(max(readiness_version),0)+1 into v_version
  from configuration.organization_readiness_evidence
  where organization_id=p_organization_id;

  insert into configuration.organization_readiness_evidence(
    organization_id,readiness_version,ready,blockers,checks,checked_by
  ) values (
    p_organization_id,v_version,(v_readiness->>'ready')::boolean,
    coalesce(v_readiness->'blockers','[]'::jsonb),coalesce(v_readiness->'checks','{}'::jsonb),p_actor_user_id
  );

  if not (v_readiness->>'ready')::boolean then
    return jsonb_build_object('active',false,'reason','readiness_incomplete','readiness',v_readiness);
  end if;

  update app.organizations set status='active',updated_at=now() where id=p_organization_id returning * into v_org;
  perform audit.write_log_as(
    p_organization_id,p_actor_user_id,null,'organization.activated','organization',p_organization_id,
    null,to_jsonb(v_org),jsonb_build_object('readiness_version',v_version,'readiness',v_readiness)
  );
  perform integration.append_domain_event(
    p_organization_id,'organization.activated','organization',p_organization_id,
    jsonb_build_object('readiness_version',v_version)
  );
  return jsonb_build_object('active',true,'organization_id',p_organization_id,'readiness_version',v_version);
end;
$$;

-- ---------------------------------------------------------------------------
-- Typed topic authorization with resource ownership checks.
-- ---------------------------------------------------------------------------
create or replace function api.authorize_realtime_topic(
  p_organization_id uuid,p_actor_user_id uuid,p_topic text
)
returns boolean
language plpgsql
stable
security definer
set search_path=pg_catalog,app,fleet,dispatch
as $$
declare
  v_parts text[];
  v_kind text;
  v_resource_id uuid;
  v_driver_id uuid;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if not exists(
    select 1 from app.organization_members m
    join app.organizations o on o.id=m.organization_id
    where m.organization_id=p_organization_id
      and m.user_id=p_actor_user_id
      and m.status='active'
      and o.status in ('trial','active')
  ) then return false; end if;

  v_parts:=string_to_array(p_topic,':');
  if array_length(v_parts,1)<>4 or v_parts[1]<>'org' or v_parts[2]<>p_organization_id::text then
    return false;
  end if;
  v_kind:=v_parts[3];
  begin v_resource_id:=v_parts[4]::uuid; exception when invalid_text_representation then return false; end;

  if v_kind='transport' then
    return app.user_has_permission(p_actor_user_id,p_organization_id,'transport.read')
      and exists(select 1 from app.transport_orders where organization_id=p_organization_id and id=v_resource_id);
  elsif v_kind='dispatch-run' then
    return app.user_has_permission(p_actor_user_id,p_organization_id,'dispatch.read')
      and exists(select 1 from dispatch.dispatch_runs where organization_id=p_organization_id and id=v_resource_id);
  elsif v_kind='assignment' then
    select d.id into v_driver_id
    from dispatch.assignments a
    join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id
    where a.organization_id=p_organization_id and a.id=v_resource_id and d.user_id=p_actor_user_id;
    return v_driver_id is not null
      or (
        app.user_has_permission(p_actor_user_id,p_organization_id,'dispatch.read')
        and exists(select 1 from dispatch.assignments where organization_id=p_organization_id and id=v_resource_id)
      );
  elsif v_kind='driver' then
    return exists(
      select 1 from fleet.drivers
      where organization_id=p_organization_id and id=v_resource_id and user_id=p_actor_user_id
    ) or (
      app.user_has_permission(p_actor_user_id,p_organization_id,'fleet.read')
      and exists(select 1 from fleet.drivers where organization_id=p_organization_id and id=v_resource_id)
    );
  end if;
  return false;
end;
$$;

-- Keep internal helpers and facades service-only.
revoke execute on function dispatch.submit_assignment_event_canonical(uuid,uuid,text,text,text,bigint,uuid,timestamptz,bigint,integer,jsonb,uuid,text,text) from public,anon,authenticated;
revoke execute on function dispatch.complete_assignment_canonical(uuid,uuid,bigint,uuid,uuid,text,text) from public,anon,authenticated;
revoke execute on function api.transition_transport_order_canonical(uuid,uuid,app.transport_status,bigint,text,uuid,uuid,text,text,text) from public,anon,authenticated;
revoke execute on all functions in schema api from public,anon,authenticated;
grant execute on function dispatch.submit_assignment_event_canonical(uuid,uuid,text,text,text,bigint,uuid,timestamptz,bigint,integer,jsonb,uuid,text,text) to service_role;
grant execute on function dispatch.complete_assignment_canonical(uuid,uuid,bigint,uuid,uuid,text,text) to service_role;
grant execute on function api.transition_transport_order_canonical(uuid,uuid,app.transport_status,bigint,text,uuid,uuid,text,text,text) to service_role;
grant execute on all functions in schema api to service_role;
grant all on configuration.organization_readiness_evidence to service_role;
grant all on fleet.driver_vehicle_shifts to service_role;
alter table fleet.driver_vehicle_shifts enable row level security;
drop policy if exists driver_vehicle_shifts_read on fleet.driver_vehicle_shifts;
create policy driver_vehicle_shifts_read on fleet.driver_vehicle_shifts
  for select to authenticated
  using (
    app.has_permission(organization_id,'fleet.read')
    or exists(
      select 1 from fleet.drivers d
      where d.organization_id=driver_vehicle_shifts.organization_id
        and d.id=driver_vehicle_shifts.driver_id
        and d.user_id=auth.uid()
    )
  );


commit;
