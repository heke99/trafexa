begin;

create table audit.audit_log (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references app.organizations(id) on delete restrict,
  actor_user_id uuid references auth.users(id) on delete set null,
  actor_type text not null,
  action text not null,
  resource_type text not null,
  resource_id uuid,
  request_id text,
  correlation_id text,
  ip_address inet,
  user_agent text,
  before_data jsonb,
  after_data jsonb,
  metadata jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);
create index audit_log_org_time_idx on audit.audit_log(organization_id, occurred_at desc);
create index audit_log_resource_idx on audit.audit_log(resource_type, resource_id, occurred_at desc);

create or replace function audit.prevent_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'audit_log_is_immutable' using errcode = '55000';
end;
$$;
create trigger audit_log_no_update before update or delete on audit.audit_log for each row execute function audit.prevent_mutation();

create or replace function audit.write_log(
  p_organization_id uuid,
  p_action text,
  p_resource_type text,
  p_resource_id uuid,
  p_before_data jsonb default null,
  p_after_data jsonb default null,
  p_metadata jsonb default '{}'::jsonb,
  p_request_id text default null,
  p_correlation_id text default null,
  p_actor_type text default 'user'
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, audit
as $$
declare
  v_id uuid;
begin
  insert into audit.audit_log(
    organization_id, actor_user_id, actor_type, action, resource_type, resource_id,
    request_id, correlation_id, before_data, after_data, metadata
  ) values (
    p_organization_id, auth.uid(), p_actor_type, p_action, p_resource_type, p_resource_id,
    p_request_id, p_correlation_id, p_before_data, p_after_data, coalesce(p_metadata, '{}'::jsonb)
  ) returning id into v_id;
  return v_id;
end;
$$;

create table integration.api_credentials (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  name text not null,
  key_prefix text not null,
  secret_hash text not null,
  scopes text[] not null default '{}',
  rate_limit_per_minute integer not null default 600,
  status text not null default 'active' check (status in ('active','revoked','expired')),
  last_used_at timestamptz,
  expires_at timestamptz,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  unique (organization_id, key_prefix)
);

create table integration.idempotency_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  scope text not null,
  idempotency_key text not null,
  payload_hash text not null,
  response_status integer,
  response_body jsonb,
  resource_id uuid,
  locked_until timestamptz,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  expires_at timestamptz not null default (now() + interval '24 hours'),
  unique (organization_id, scope, idempotency_key)
);
create index idempotency_records_expiry_idx on integration.idempotency_records(expires_at);

create table integration.domain_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  event_type text not null,
  event_version integer not null default 1,
  aggregate_type text not null,
  aggregate_id uuid not null,
  sequence_number bigint not null,
  request_id text,
  correlation_id text,
  payload jsonb not null,
  occurred_at timestamptz not null default now(),
  published_at timestamptz,
  queue_message_id bigint,
  created_at timestamptz not null default now(),
  unique (aggregate_type, aggregate_id, sequence_number)
);
create index domain_events_unpublished_idx on integration.domain_events(created_at) where published_at is null;

create or replace function integration.append_domain_event(
  p_organization_id uuid,
  p_event_type text,
  p_aggregate_type text,
  p_aggregate_id uuid,
  p_payload jsonb,
  p_request_id text default null,
  p_correlation_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, integration
as $$
declare
  v_sequence bigint;
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_aggregate_type || ':' || p_aggregate_id::text, 0));
  select coalesce(max(sequence_number), 0) + 1 into v_sequence
  from integration.domain_events
  where aggregate_type = p_aggregate_type and aggregate_id = p_aggregate_id;

  insert into integration.domain_events(
    organization_id, event_type, aggregate_type, aggregate_id, sequence_number,
    request_id, correlation_id, payload
  ) values (
    p_organization_id, p_event_type, p_aggregate_type, p_aggregate_id, v_sequence,
    p_request_id, p_correlation_id, p_payload
  ) returning id into v_id;
  return v_id;
end;
$$;

create table integration.webhook_subscriptions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  url text not null check (url ~ '^https://'),
  event_types text[] not null,
  secret_ciphertext text not null,
  secret_version integer not null default 1,
  is_active boolean not null default true,
  timeout_ms integer not null default 10000 check (timeout_ms between 1000 and 30000),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, url)
);
create trigger webhook_subscriptions_touch_updated_at before update on integration.webhook_subscriptions for each row execute function app.touch_updated_at();

create table integration.webhook_deliveries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  subscription_id uuid not null references integration.webhook_subscriptions(id) on delete cascade,
  domain_event_id uuid not null references integration.domain_events(id) on delete cascade,
  status integration.delivery_status not null default 'pending',
  attempt_count integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  last_attempt_at timestamptz,
  delivered_at timestamptz,
  response_status integer,
  response_headers jsonb,
  response_body_excerpt text,
  error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (subscription_id, domain_event_id)
);
create index webhook_deliveries_pending_idx on integration.webhook_deliveries(next_attempt_at) where status in ('pending','retrying');
create trigger webhook_deliveries_touch_updated_at before update on integration.webhook_deliveries for each row execute function app.touch_updated_at();

create table integration.adapter_configurations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  adapter_type text not null,
  name text not null,
  state text not null default 'draft' check (state in ('draft','active','paused','error','disabled')),
  config_ciphertext text not null,
  mapping_version integer not null default 1,
  last_healthcheck_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger adapter_configurations_touch_updated_at before update on integration.adapter_configurations for each row execute function app.touch_updated_at();

create table integration.import_jobs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  import_type text not null,
  source text not null,
  status text not null default 'uploaded' check (status in ('uploaded','validating','preview_ready','processing','completed','failed','rolled_back')),
  idempotency_key text,
  source_file_path text,
  preview jsonb,
  error_report jsonb,
  processed_rows integer not null default 0,
  failed_rows integer not null default 0,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  unique (organization_id, idempotency_key)
);

create table integration.export_jobs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  export_type text not null,
  status text not null default 'queued' check (status in ('queued','processing','completed','failed','expired')),
  filters jsonb not null default '{}'::jsonb,
  output_file_path text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  expires_at timestamptz
);

commit;
