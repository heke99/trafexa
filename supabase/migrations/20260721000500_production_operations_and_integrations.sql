begin;

-- Complete onboarding/readiness is stored as versioned server-side state.
create table if not exists configuration.organization_onboarding_steps (
  organization_id uuid not null references app.organizations(id) on delete cascade,
  step_key text not null check (step_key in ('company','locale_region','operations','workflows','dispatch','integrations','communications','resources','activation_test')),
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'incomplete' check (status in ('incomplete','complete','blocked')),
  completed_by uuid references auth.users(id) on delete set null,
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (organization_id,step_key)
);

insert into configuration.organization_onboarding_steps(organization_id,step_key)
select o.id,s.step_key
from app.organizations o
cross join (values ('company'),('locale_region'),('operations'),('workflows'),('dispatch'),('integrations'),('communications'),('resources'),('activation_test')) s(step_key)
on conflict do nothing;

create or replace function configuration.seed_onboarding_steps()
returns trigger language plpgsql security definer set search_path=pg_catalog,configuration as $$
begin
  insert into configuration.organization_onboarding_steps(organization_id,step_key)
  select new.id,s.step_key from (values ('company'),('locale_region'),('operations'),('workflows'),('dispatch'),('integrations'),('communications'),('resources'),('activation_test')) s(step_key)
  on conflict do nothing;
  return new;
end; $$;
drop trigger if exists organizations_seed_onboarding on app.organizations;
create trigger organizations_seed_onboarding after insert on app.organizations for each row execute function configuration.seed_onboarding_steps();

-- Adapter secrets are Vault references, never client-controlled ciphertext.
alter table integration.adapter_configurations add column if not exists secret_id uuid;
alter table integration.adapter_configurations alter column config_ciphertext drop not null;
alter table integration.adapter_configurations add column if not exists health_status text not null default 'unknown' check (health_status in ('unknown','healthy','degraded','down'));

alter table integration.import_jobs add constraint import_jobs_org_id_uq unique (organization_id,id);
alter table integration.export_jobs add constraint export_jobs_org_id_uq unique (organization_id,id);

create table if not exists integration.import_job_rows (
  id bigint generated always as identity primary key,
  organization_id uuid not null references app.organizations(id) on delete cascade,
  import_job_id uuid not null references integration.import_jobs(id) on delete cascade,
  row_number integer not null,
  source_payload jsonb not null,
  normalized_payload jsonb,
  status text not null default 'pending' check (status in ('pending','valid','invalid','applied','rolled_back')),
  error_codes text[] not null default '{}',
  target_resource_type text,
  target_resource_id uuid,
  unique(import_job_id,row_number),
  foreign key (organization_id,import_job_id) references integration.import_jobs(organization_id,id) on delete cascade
);
create table if not exists integration.adapter_health_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null references app.organizations(id) on delete cascade,
  adapter_id uuid not null references integration.adapter_configurations(id) on delete cascade,
  status text not null check (status in ('healthy','degraded','down')),
  latency_ms integer,
  error_code text,
  occurred_at timestamptz not null default now()
);

create table if not exists integration.principal_rate_windows (
  organization_id uuid not null references app.organizations(id) on delete cascade,
  principal_key text not null,
  window_started_at timestamptz not null,
  request_count integer not null default 0,
  primary key(organization_id,principal_key,window_started_at)
);

create or replace function api.consume_user_rate_limit(p_organization_id uuid,p_actor_user_id uuid,p_limit integer default 600)
returns integer language plpgsql security definer set search_path=pg_catalog,app,integration as $$
declare v_count integer; v_window timestamptz:=date_trunc('minute',now());
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if not exists(select 1 from app.organization_members where organization_id=p_organization_id and user_id=p_actor_user_id and status='active') then raise exception 'organization_membership_required' using errcode='42501'; end if;
  insert into integration.principal_rate_windows(organization_id,principal_key,window_started_at,request_count) values(p_organization_id,'user:'||p_actor_user_id::text,v_window,1)
  on conflict(organization_id,principal_key,window_started_at) do update set request_count=integration.principal_rate_windows.request_count+1 returning request_count into v_count;
  if v_count>greatest(60,least(p_limit,5000)) then raise exception 'rate_limit_exceeded' using errcode='P0001'; end if;
  return v_count;
end; $$;

create table if not exists integration.request_metrics (
  id bigint generated always as identity primary key,
  organization_id uuid references app.organizations(id) on delete cascade,
  request_id text not null,
  correlation_id text,
  route text not null,
  method text not null,
  status_code integer not null,
  duration_ms integer not null,
  principal_type text not null,
  occurred_at timestamptz not null default now()
);
create index if not exists request_metrics_org_time_idx on integration.request_metrics(organization_id,occurred_at desc);

create table if not exists app.chat_threads (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid references app.transport_orders(id) on delete cascade,
  assignment_id uuid references dispatch.assignments(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(organization_id,id),
  foreign key (organization_id,transport_order_id) references app.transport_orders(organization_id,id),
  foreign key (organization_id,assignment_id) references dispatch.assignments(organization_id,id)
);
create table if not exists app.chat_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  thread_id uuid not null,
  sender_user_id uuid references auth.users(id) on delete set null,
  body text not null check (length(body) between 1 and 4000),
  original_locale text not null default 'sv-SE',
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  foreign key (organization_id,thread_id) references app.chat_threads(organization_id,id) on delete cascade
);

create table if not exists billing.usage_meter_events (
  id bigint generated always as identity primary key,
  organization_id uuid not null references app.organizations(id) on delete cascade,
  metric_key text not null,
  quantity bigint not null check (quantity>=0),
  resource_id uuid,
  idempotency_key text not null,
  occurred_at timestamptz not null default now(),
  unique(organization_id,metric_key,idempotency_key)
);

create or replace function api.require_entitlement(p_organization_id uuid,p_key text,p_increment bigint default 0)
returns void language plpgsql security definer set search_path=pg_catalog,app,billing as $$
declare v_enabled boolean; v_limit bigint; v_used bigint;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  select enabled,limit_value into v_enabled,v_limit from app.entitlements where organization_id=p_organization_id and key=p_key;
  if coalesce(v_enabled,false)=false then raise exception 'entitlement_required:%',p_key using errcode='42501'; end if;
  if v_limit is not null then
    select coalesce(sum(quantity),0) into v_used from billing.usage_meter_events where organization_id=p_organization_id and metric_key=p_key and occurred_at>=date_trunc('month',now());
    if v_used+p_increment>v_limit then raise exception 'entitlement_limit_exceeded:%',p_key using errcode='P0001'; end if;
  end if;
end; $$;

create or replace function api.save_onboarding_step(p_organization_id uuid,p_step_key text,p_payload jsonb,p_mark_complete boolean,p_actor_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,configuration,audit as $$
declare v_row configuration.organization_onboarding_steps%rowtype;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then raise exception 'permission_denied:organization.manage' using errcode='42501'; end if;
  insert into configuration.organization_onboarding_steps(organization_id,step_key,payload,status,completed_by,completed_at,updated_at)
  values(p_organization_id,p_step_key,coalesce(p_payload,'{}'::jsonb),case when p_mark_complete then 'complete' else 'incomplete' end,case when p_mark_complete then p_actor_user_id end,case when p_mark_complete then now() end,now())
  on conflict(organization_id,step_key) do update set payload=excluded.payload,status=excluded.status,completed_by=excluded.completed_by,completed_at=excluded.completed_at,updated_at=now()
  returning * into v_row;
  perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'onboarding.step_saved','onboarding_step',null,null,to_jsonb(v_row),jsonb_build_object('step_key',p_step_key));
  return to_jsonb(v_row);
end; $$;

create or replace function api.get_onboarding(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,app,configuration as $$
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.read') and not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then raise exception 'permission_denied' using errcode='42501'; end if;
  return jsonb_build_object('steps',(select coalesce(jsonb_agg(to_jsonb(s) order by s.step_key),'[]'::jsonb) from configuration.organization_onboarding_steps s where s.organization_id=p_organization_id));
end; $$;

create or replace function api.activate_organization(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,configuration,audit as $$
declare v_missing text[];
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then raise exception 'permission_denied:organization.manage' using errcode='42501'; end if;
  select array_agg(step_key order by step_key) into v_missing from configuration.organization_onboarding_steps where organization_id=p_organization_id and status<>'complete';
  if coalesce(array_length(v_missing,1),0)>0 then raise exception 'readiness_incomplete:%',array_to_string(v_missing,',') using errcode='P0001'; end if;
  update app.organizations set status='active',updated_at=now() where id=p_organization_id and status='trial';
  perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'organization.activated','organization',p_organization_id,null,jsonb_build_object('status','active'));
  return jsonb_build_object('active',true,'organization_id',p_organization_id);
end; $$;

create or replace function api.create_import_job(p_organization_id uuid,p_import_type text,p_source text,p_source_file_path text,p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,integration,pgmq,audit as $$
declare v_job integration.import_jobs%rowtype;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.manage','integration.manage');
  insert into integration.import_jobs(organization_id,import_type,source,idempotency_key,source_file_path,created_by)
  values(p_organization_id,p_import_type,p_source,p_idempotency_key,p_source_file_path,p_actor_user_id)
  on conflict(organization_id,idempotency_key) do update set idempotency_key=excluded.idempotency_key returning * into v_job;
  perform pgmq.send('erp_imports',jsonb_build_object('import_job_id',v_job.id));
  perform audit.write_log_as(p_organization_id,p_actor_user_id,p_api_credential_id,'import.created','import_job',v_job.id,null,to_jsonb(v_job));
  return to_jsonb(v_job);
end; $$;

create or replace function api.list_import_jobs(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,api,integration as $$
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.read','integration.read'); return jsonb_build_object('data',(select coalesce(jsonb_agg(to_jsonb(j) order by j.created_at desc),'[]'::jsonb) from (select * from integration.import_jobs where organization_id=p_organization_id order by created_at desc limit greatest(1,least(p_limit,100))) j)); end; $$;

create or replace function api.create_export_job(p_organization_id uuid,p_export_type text,p_filters jsonb,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,integration,pgmq,audit as $$
declare v_job integration.export_jobs%rowtype;
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.manage','integration.manage'); insert into integration.export_jobs(organization_id,export_type,filters,created_by,expires_at) values(p_organization_id,p_export_type,coalesce(p_filters,'{}'::jsonb),p_actor_user_id,now()+interval '24 hours') returning * into v_job; perform pgmq.send('erp_exports',jsonb_build_object('export_job_id',v_job.id)); perform audit.write_log_as(p_organization_id,p_actor_user_id,p_api_credential_id,'export.created','export_job',v_job.id,null,to_jsonb(v_job)); return to_jsonb(v_job); end; $$;

create or replace function api.list_export_jobs(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,api,integration as $$
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.read','integration.read'); return jsonb_build_object('data',(select coalesce(jsonb_agg(to_jsonb(j) order by j.created_at desc),'[]'::jsonb) from (select * from integration.export_jobs where organization_id=p_organization_id order by created_at desc limit greatest(1,least(p_limit,100))) j)); end; $$;

create or replace function api.request_route_calculation(p_organization_id uuid,p_transport_order_id uuid,p_provider text,p_actor_user_id uuid,p_api_credential_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,app,tracking,pgmq,integration as $$
declare v_snapshot_id uuid;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.update','transport.update');
  perform api.require_entitlement(p_organization_id,'transport_core',0);
  if not exists(select 1 from app.transport_orders where organization_id=p_organization_id and id=p_transport_order_id) then raise exception 'transport_not_found' using errcode='P0002'; end if;
  insert into tracking.route_snapshots(organization_id,transport_order_id,provider,request_payload,response_metadata,distance_meters,duration_seconds,calculated_at)
  values(p_organization_id,p_transport_order_id,p_provider,jsonb_build_object('idempotency_key',p_idempotency_key),'{}'::jsonb,0,0,now()) returning id into v_snapshot_id;
  perform pgmq.send('route_calculations',jsonb_build_object('route_snapshot_id',v_snapshot_id));
  return jsonb_build_object('route_snapshot_id',v_snapshot_id,'status','queued');
end; $$;

create or replace function api.list_invoice_bases(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,api,billing as $$
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'billing.read','billing.read'); return jsonb_build_object('data',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select * from billing.customer_invoice_bases where organization_id=p_organization_id order by created_at desc limit greatest(1,least(p_limit,100))) x)); end; $$;

create or replace function api.approve_invoice_basis(p_organization_id uuid,p_invoice_basis_id uuid,p_actor_user_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,billing,audit,integration as $$
declare v_row billing.customer_invoice_bases%rowtype;
begin if not app.user_has_permission(p_actor_user_id,p_organization_id,'billing.manage') then raise exception 'permission_denied:billing.manage' using errcode='42501'; end if; update billing.customer_invoice_bases set status='approved',approved_by=p_actor_user_id,approved_at=now() where organization_id=p_organization_id and id=p_invoice_basis_id and status='ready' returning * into v_row; if not found then raise exception 'invoice_basis_not_ready' using errcode='P0001'; end if; perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'invoice_basis.approved','invoice_basis',v_row.id,null,to_jsonb(v_row)); perform integration.append_domain_event(p_organization_id,'invoice_basis.ready','invoice_basis',v_row.id,to_jsonb(v_row)); return to_jsonb(v_row); end; $$;

create or replace function api.list_carrier_settlements(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,api,billing as $$
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'billing.read','billing.read'); return jsonb_build_object('data',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select * from billing.carrier_settlements where organization_id=p_organization_id order by created_at desc limit greatest(1,least(p_limit,100))) x)); end; $$;

create or replace function api.approve_carrier_settlement(p_organization_id uuid,p_settlement_id uuid,p_actor_user_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,billing,audit,integration as $$
declare v_row billing.carrier_settlements%rowtype;
begin if not app.user_has_permission(p_actor_user_id,p_organization_id,'billing.manage') then raise exception 'permission_denied:billing.manage' using errcode='42501'; end if; update billing.carrier_settlements set status='approved',approved_by=p_actor_user_id,approved_at=now() where organization_id=p_organization_id and id=p_settlement_id and status='ready' returning * into v_row; if not found then raise exception 'settlement_not_ready' using errcode='P0001'; end if; perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'carrier_settlement.approved','carrier_settlement',v_row.id,null,to_jsonb(v_row)); perform integration.append_domain_event(p_organization_id,'carrier_settlement.ready','carrier_settlement',v_row.id,to_jsonb(v_row)); return to_jsonb(v_row); end; $$;

create or replace function api.authorize_realtime_topic(p_organization_id uuid,p_actor_user_id uuid,p_topic text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog,app as $$
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if not exists(select 1 from app.organization_members m where m.organization_id=p_organization_id and m.user_id=p_actor_user_id and m.status='active') then return false; end if;
  return p_topic in ('organization:'||p_organization_id::text) or p_topic like 'transport:%' or p_topic like 'dispatch:%' or p_topic like 'driver:%' or p_topic like 'carrier:%';
end; $$;

create or replace function api.record_request_metric(p_organization_id uuid,p_request_id text,p_correlation_id text,p_route text,p_method text,p_status_code integer,p_duration_ms integer,p_principal_type text)
returns void language plpgsql security definer set search_path=pg_catalog,app,integration as $$
begin if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if; insert into integration.request_metrics(organization_id,request_id,correlation_id,route,method,status_code,duration_ms,principal_type) values(p_organization_id,p_request_id,p_correlation_id,left(p_route,300),left(p_method,10),p_status_code,greatest(p_duration_ms,0),left(p_principal_type,30)); end; $$;

create or replace function api.dependency_readiness()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,app,pgmq,vault,integration as $$
declare v_queues integer; v_vault boolean;
begin if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if; select count(*) into v_queues from pgmq.meta where queue_name in ('outbound_webhooks','push_notifications','sms_notifications','email_notifications','document_processing','dispatch_escalations','route_calculations','billing_calculations','erp_imports','erp_exports'); select count(*)>=0 into v_vault from vault.decrypted_secrets; return jsonb_build_object('database',true,'queues',v_queues>=10,'vault',v_vault,'ready',v_queues>=10); end; $$;

-- Queues not created by the earlier migration.
do $$ begin
  if not exists(select 1 from pgmq.meta where queue_name='erp_imports') then perform pgmq.create('erp_imports'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='erp_exports') then perform pgmq.create('erp_exports'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='eta_recalculations') then perform pgmq.create('eta_recalculations'); end if;
  if not exists(select 1 from pgmq.meta where queue_name='audit_exports') then perform pgmq.create('audit_exports'); end if;
end $$;

-- Bounded retention jobs.
select cron.unschedule(jobid) from cron.job where jobname in ('trafexa-gps-retention','trafexa-notification-retention','trafexa-worker-heartbeat-retention');
select cron.schedule('trafexa-gps-retention','41 2 * * *',$$delete from tracking.driver_positions where received_at<now()-interval '90 days';$$);
select cron.schedule('trafexa-notification-retention','51 2 * * *',$$delete from app.notification_deliveries where created_at<now()-interval '180 days' and status in ('delivered','cancelled');$$);
select cron.schedule('trafexa-worker-heartbeat-retention','7 3 * * *',$$delete from integration.worker_heartbeats where last_seen_at<now()-interval '7 days';$$);

revoke execute on all functions in schema api from public,anon,authenticated;
revoke execute on function configuration.seed_onboarding_steps() from public,anon,authenticated;
grant execute on all functions in schema api to service_role;
grant execute on function configuration.seed_onboarding_steps() to service_role;
grant all on configuration.organization_onboarding_steps,integration.import_job_rows,integration.adapter_health_events,integration.request_metrics,integration.principal_rate_windows,app.chat_threads,app.chat_messages,billing.usage_meter_events to service_role;

commit;
