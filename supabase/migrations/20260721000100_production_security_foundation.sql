begin;

-- Hosted Supabase modules. These are required in every Trafexa Cloud environment.
create extension if not exists supabase_vault;
create extension if not exists pgmq;
create extension if not exists pg_cron;

create schema if not exists api;
revoke all on schema api from public, anon, authenticated;
grant usage on schema api to service_role;

-- Internal schemas are never Data API surfaces. All application commands pass through
-- the Next.js API and service-only functions in the api schema.
revoke usage on schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration from anon, authenticated;
grant usage on schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration to service_role;

-- Explicit platform authority. Platform roles are not tenant roles.
create table if not exists app.platform_user_roles (
  user_id uuid not null references auth.users(id) on delete cascade,
  role_key text not null check (role_key in ('platform_superadmin','platform_support')),
  granted_by uuid references auth.users(id) on delete set null,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz,
  primary key (user_id, role_key)
);

alter table app.roles add column if not exists role_scope text;
update app.roles
set role_scope = case
  when key in ('platform_superadmin','platform_support') then 'platform'
  when organization_id is null then 'tenant_template'
  else 'tenant_custom'
end
where role_scope is null;
alter table app.roles alter column role_scope set not null;
alter table app.roles add constraint roles_scope_check check (role_scope in ('platform','tenant_template','tenant_custom'));

insert into app.permissions(key,description,category)
values ('members.assign_owner','Assign or remove the tenant owner role','organization')
on conflict (key) do nothing;
insert into app.role_permissions(role_id,permission_key)
select r.id,'members.assign_owner'
from app.roles r
where r.key='tenant_owner' and r.role_scope='tenant_template'
on conflict do nothing;

alter table app.member_roles add column if not exists organization_id uuid;
update app.member_roles mr
set organization_id=m.organization_id
from app.organization_members m
where m.id=mr.member_id and mr.organization_id is null;
alter table app.member_roles alter column organization_id set not null;
alter table app.member_roles
  add constraint member_roles_organization_fk foreign key (organization_id) references app.organizations(id) on delete cascade,
  add constraint member_roles_member_tenant_fk foreign key (organization_id,member_id) references app.organization_members(organization_id,id) on delete cascade,
  add constraint member_roles_unit_tenant_fk foreign key (organization_id,unit_id) references app.organization_units(organization_id,id) on delete cascade;

alter table app.organization_units
  add constraint organization_units_parent_tenant_fk foreign key (organization_id,parent_id) references app.organization_units(organization_id,id) on delete set null;
alter table app.organization_members
  add constraint organization_members_default_unit_tenant_fk foreign key (organization_id,default_unit_id) references app.organization_units(organization_id,id) on delete set null;

create or replace function app.user_has_permission(
  p_user_id uuid,
  p_organization_id uuid,
  p_permission text
)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, app
as $$
  select exists (
    select 1
    from app.organization_members m
    join app.member_roles mr
      on mr.organization_id=m.organization_id and mr.member_id=m.id
    join app.roles r on r.id=mr.role_id
    join app.role_permissions rp on rp.role_id=r.id
    where m.organization_id=p_organization_id
      and m.user_id=p_user_id
      and m.status='active'
      and r.role_scope in ('tenant_template','tenant_custom')
      and (r.organization_id is null or r.organization_id=p_organization_id)
      and rp.permission_key=p_permission
      and mr.valid_from<=now()
      and (mr.valid_until is null or mr.valid_until>now())
  ) or exists (
    select 1
    from app.support_access_grants g
    where g.organization_id=p_organization_id
      and g.support_user_id=p_user_id
      and g.valid_from<=now()
      and g.valid_until>now()
      and g.revoked_at is null
      and p_permission=any(g.permissions)
  )
$$;

create or replace function app.has_platform_role(p_user_id uuid,p_role_key text)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, app
as $$
  select exists (
    select 1 from app.platform_user_roles p
    where p.user_id=p_user_id and p.role_key=p_role_key and p.revoked_at is null
  )
$$;

create or replace function app.validate_member_role()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, app
as $$
declare
  v_member app.organization_members%rowtype;
  v_role app.roles%rowtype;
  v_unit_org uuid;
  v_owner_count integer;
begin
  select * into v_member from app.organization_members where id=new.member_id;
  if not found then raise exception 'member_not_found' using errcode='23503'; end if;
  new.organization_id := v_member.organization_id;

  select * into v_role from app.roles where id=new.role_id;
  if not found then raise exception 'role_not_found' using errcode='23503'; end if;
  if v_role.role_scope='platform' then
    raise exception 'platform_role_cannot_be_assigned_to_tenant_member' using errcode='42501';
  end if;
  if v_role.role_scope='tenant_custom' and v_role.organization_id<>v_member.organization_id then
    raise exception 'cross_tenant_role_assignment' using errcode='42501';
  end if;

  if new.unit_id is not null then
    select organization_id into v_unit_org from app.organization_units where id=new.unit_id;
    if v_unit_org is distinct from v_member.organization_id then
      raise exception 'cross_tenant_unit_assignment' using errcode='42501';
    end if;
  end if;

  if v_role.key='tenant_owner' and not app.is_service_role() then
    select count(*) into v_owner_count
    from app.member_roles mr
    join app.roles r on r.id=mr.role_id and r.key='tenant_owner'
    where mr.organization_id=v_member.organization_id
      and mr.valid_from<=now()
      and (mr.valid_until is null or mr.valid_until>now());

    -- The bootstrap owner may assign itself when the tenant has no owner yet.
    if not (v_owner_count=0 and v_member.user_id=auth.uid())
       and not app.user_has_permission(auth.uid(),v_member.organization_id,'members.assign_owner') then
      raise exception 'permission_denied:members.assign_owner' using errcode='42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists member_roles_validate_scope on app.member_roles;
create trigger member_roles_validate_scope
before insert or update on app.member_roles
for each row execute function app.validate_member_role();

-- Ensure transport-facing foreign keys cannot point into another tenant.
alter table app.transport_status_events add constraint transport_status_events_org_id_uidx unique (organization_id,id);
alter table app.transport_status_events
  add constraint transport_status_events_corrects_tenant_fk foreign key (organization_id,corrects_event_id)
    references app.transport_status_events(organization_id,id) on delete set null;

alter table tracking.route_snapshots add constraint route_snapshots_org_id_uidx unique (organization_id,id);
alter table tracking.eta_updates
  add constraint eta_updates_route_snapshot_tenant_fk foreign key (organization_id,route_snapshot_id)
    references tracking.route_snapshots(organization_id,id) on delete set null;

alter table billing.rate_agreements add constraint rate_agreements_org_id_uidx unique (organization_id,id);
alter table billing.rate_versions add constraint rate_versions_org_id_uidx unique (organization_id,id);
alter table billing.rate_versions
  add constraint rate_versions_agreement_tenant_fk foreign key (organization_id,rate_agreement_id)
    references billing.rate_agreements(organization_id,id) on delete cascade;

alter table billing.customer_invoice_bases add constraint invoice_bases_org_id_uidx unique (organization_id,id);
alter table billing.carrier_settlements add constraint carrier_settlements_org_id_uidx unique (organization_id,id);
alter table billing.disputes
  add constraint disputes_invoice_basis_tenant_fk foreign key (organization_id,invoice_basis_id)
    references billing.customer_invoice_bases(organization_id,id) on delete set null,
  add constraint disputes_carrier_settlement_tenant_fk foreign key (organization_id,carrier_settlement_id)
    references billing.carrier_settlements(organization_id,id) on delete set null;

alter table integration.webhook_subscriptions add constraint webhook_subscriptions_org_id_uidx unique (organization_id,id);
alter table integration.domain_events add constraint domain_events_org_id_uidx unique (organization_id,id);
alter table integration.webhook_deliveries
  add constraint webhook_deliveries_subscription_tenant_fk foreign key (organization_id,subscription_id)
    references integration.webhook_subscriptions(organization_id,id) on delete cascade,
  add constraint webhook_deliveries_event_tenant_fk foreign key (organization_id,domain_event_id)
    references integration.domain_events(organization_id,id) on delete cascade;

-- Published configuration and price versions are immutable. New versions must be created.
create or replace function configuration.prevent_published_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  if old.state='published' then
    raise exception 'published_version_is_immutable' using errcode='55000';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;

create trigger workflow_versions_published_immutable before update or delete on configuration.workflow_versions
for each row execute function configuration.prevent_published_mutation();
create trigger dispatch_policy_versions_published_immutable before update or delete on configuration.dispatch_policy_versions
for each row execute function configuration.prevent_published_mutation();
create trigger rate_versions_published_immutable before update or delete on billing.rate_versions
for each row execute function configuration.prevent_published_mutation();

-- API credentials and principal-aware rate limiting.
create table if not exists integration.api_rate_windows (
  credential_id uuid not null references integration.api_credentials(id) on delete cascade,
  window_started_at timestamptz not null,
  request_count integer not null default 0 check (request_count>=0),
  primary key (credential_id,window_started_at)
);
create index if not exists api_rate_windows_expiry_idx on integration.api_rate_windows(window_started_at);

create or replace function api.authenticate_api_key(p_api_key text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, integration
as $$
declare
  v_credential integration.api_credentials%rowtype;
  v_window timestamptz := date_trunc('minute',now());
  v_count integer;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if p_api_key is null or length(p_api_key)<32 then return null; end if;

  select * into v_credential
  from integration.api_credentials c
  where c.secret_hash=encode(digest(p_api_key,'sha256'),'hex')
    and c.status='active'
    and (c.expires_at is null or c.expires_at>now())
  for update;
  if not found then return null; end if;

  insert into integration.api_rate_windows(credential_id,window_started_at,request_count)
  values(v_credential.id,v_window,1)
  on conflict (credential_id,window_started_at)
  do update set request_count=integration.api_rate_windows.request_count+1
  returning request_count into v_count;
  if v_count>v_credential.rate_limit_per_minute then
    raise exception 'rate_limit_exceeded' using errcode='P0001';
  end if;

  update integration.api_credentials set last_used_at=now() where id=v_credential.id;
  return jsonb_build_object(
    'credential_id',v_credential.id,
    'organization_id',v_credential.organization_id,
    'scopes',v_credential.scopes,
    'rate_limit_per_minute',v_credential.rate_limit_per_minute,
    'window_request_count',v_count
  );
end;
$$;

create or replace function api.authorize_user(p_user_id uuid,p_organization_id uuid,p_permission text)
returns boolean
language plpgsql
stable
security definer
set search_path = pg_catalog, app
as $$
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  return app.user_has_permission(p_user_id,p_organization_id,p_permission);
end;
$$;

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
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if num_nonnulls(p_actor_user_id,p_api_credential_id)<>1 then
    raise exception 'exactly_one_principal_required' using errcode='22023';
  end if;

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

-- Registered devices and bounded tracking sessions prevent arbitrary GPS writes.
create table if not exists tracking.device_registrations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid not null,
  device_id text not null,
  platform text not null check (platform in ('ios','android','web')),
  public_key text,
  app_version text,
  status text not null default 'active' check (status in ('active','revoked','replaced')),
  registered_at timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at timestamptz,
  unique (organization_id,device_id),
  unique (organization_id,id),
  foreign key (organization_id,driver_id) references fleet.drivers(organization_id,id) on delete cascade
);

create table if not exists tracking.tracking_sessions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  assignment_id uuid not null,
  driver_id uuid not null,
  device_registration_id uuid not null,
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  ended_at timestamptz,
  last_sequence_number bigint not null default 0,
  last_position geography(point,4326),
  last_position_at timestamptz,
  status text not null default 'active' check (status in ('active','ended','revoked','expired')),
  unique (organization_id,id),
  foreign key (organization_id,assignment_id) references dispatch.assignments(organization_id,id) on delete cascade,
  foreign key (organization_id,driver_id) references fleet.drivers(organization_id,id) on delete cascade,
  foreign key (organization_id,device_registration_id) references tracking.device_registrations(organization_id,id) on delete cascade,
  check (expires_at>started_at)
);
create unique index if not exists tracking_sessions_one_active_per_assignment_device
on tracking.tracking_sessions(assignment_id,device_registration_id) where status='active';

alter table tracking.driver_positions add column if not exists tracking_session_id uuid;
alter table tracking.driver_positions add column if not exists sequence_number bigint;
alter table tracking.driver_positions
  add constraint driver_positions_tracking_session_tenant_fk foreign key (organization_id,tracking_session_id)
    references tracking.tracking_sessions(organization_id,id) on delete set null;
create unique index if not exists driver_positions_session_sequence_uidx
on tracking.driver_positions(tracking_session_id,sequence_number)
where tracking_session_id is not null and sequence_number is not null;

-- Worker leases and document quarantine metadata.
alter table integration.webhook_deliveries add column if not exists worker_id text;
alter table integration.webhook_deliveries add column if not exists lease_expires_at timestamptz;
alter table app.notification_deliveries add column if not exists worker_id text;
alter table app.notification_deliveries add column if not exists lease_expires_at timestamptz;
alter table app.notification_deliveries add column if not exists error_code text;
alter table documents.document_versions add column if not exists worker_id text;
alter table documents.document_versions add column if not exists lease_expires_at timestamptz;
alter table documents.document_versions add column if not exists scan_error_code text;
alter table documents.document_versions add column if not exists scanned_at timestamptz;

create table if not exists integration.worker_heartbeats (
  worker_name text not null,
  worker_id text not null,
  environment text not null,
  started_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  last_success_at timestamptz,
  last_error_at timestamptz,
  last_error_code text,
  metadata jsonb not null default '{}'::jsonb,
  primary key (worker_name,worker_id)
);

-- Webhook secrets are stored in Supabase Vault, never reversible application ciphertext.
alter table integration.webhook_subscriptions add column if not exists secret_id uuid;
alter table integration.webhook_subscriptions alter column secret_ciphertext drop not null;
alter table integration.webhook_subscriptions
  add constraint webhook_subscription_secret_required check (secret_id is not null or secret_ciphertext is not null);

-- Queues are durable; workers use PGMQ visibility timeouts as their lease.
do $$
begin
  if not exists(select 1 from pgmq.meta where queue_name='outbound_webhooks') then perform pgmq.create('outbound_webhooks'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='push_notifications') then perform pgmq.create('push_notifications'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='sms_notifications') then perform pgmq.create('sms_notifications'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='email_notifications') then perform pgmq.create('email_notifications'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='document_processing') then perform pgmq.create('document_processing'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='dispatch_escalations') then perform pgmq.create('dispatch_escalations'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='route_calculations') then perform pgmq.create('route_calculations'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='billing_calculations') then perform pgmq.create('billing_calculations'); end if;
end;
$$;

-- Client-side direct mutations are forbidden even if a schema is accidentally exposed later.
revoke all on all tables in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration from anon, authenticated;
revoke all on all sequences in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration from anon, authenticated;
revoke execute on all functions in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration from public, anon, authenticated;
grant all on all tables in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration to service_role;
grant all on all sequences in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration to service_role;
grant execute on all functions in schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration to service_role;

-- The public-facing API facade itself is service-only and invoked by the trusted API layer.
revoke execute on all functions in schema api from public,anon,authenticated;
grant execute on function api.authenticate_api_key(text) to service_role;
grant execute on function api.authorize_user(uuid,uuid,text) to service_role;
grant execute on function api.require_principal(uuid,uuid,uuid,text,text) to service_role;

-- Storage is private and uploaded through short-lived signed URLs. Direct writes are denied.
drop policy if exists storage_tenant_read on storage.objects;
drop policy if exists storage_document_write on storage.objects;
drop policy if exists storage_export_write on storage.objects;
drop policy if exists storage_document_update on storage.objects;
drop policy if exists storage_document_delete on storage.objects;
-- No authenticated direct Storage policies are recreated. The API issues short-lived signed
-- upload/download URLs after tenant, assignment and document authorization.

-- Routine database jobs. Edge workers are invoked by the platform scheduler, while SQL-only
-- maintenance stays inside Postgres.
select cron.schedule('trafexa-expire-offers','* * * * *',$$select dispatch.expire_offers(1000);$$);
select cron.schedule('trafexa-materialize-webhooks','* * * * *',$$select integration.materialize_webhook_deliveries(1000);$$);
select cron.schedule('trafexa-idempotency-retention','17 * * * *',$$delete from integration.idempotency_records where expires_at<now();$$);
select cron.schedule('trafexa-rate-limit-retention','23 * * * *',$$delete from integration.api_rate_windows where window_started_at<now()-interval '2 hours';$$);

commit;
