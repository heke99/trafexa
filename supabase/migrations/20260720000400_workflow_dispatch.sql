begin;

create table configuration.workflow_definitions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  key text not null,
  name text not null,
  description text,
  active_version integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, key),
  unique (organization_id, id)
);
create trigger workflow_definitions_touch_updated_at before update on configuration.workflow_definitions for each row execute function app.touch_updated_at();

create table configuration.workflow_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  workflow_definition_id uuid not null,
  version integer not null check (version > 0),
  state text not null default 'draft' check (state in ('draft','published','retired')),
  definition jsonb not null,
  checksum text not null,
  published_at timestamptz,
  published_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (workflow_definition_id, version),
  foreign key (organization_id, workflow_definition_id) references configuration.workflow_definitions(organization_id, id) on delete cascade
);

create table configuration.dispatch_policies (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  key text not null,
  name text not null,
  active_version integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, key),
  unique (organization_id, id)
);
create trigger dispatch_policies_touch_updated_at before update on configuration.dispatch_policies for each row execute function app.touch_updated_at();

create table configuration.dispatch_policy_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  dispatch_policy_id uuid not null,
  version integer not null check (version > 0),
  strategy dispatch.strategy not null,
  acceptance_seconds integer not null default 60 check (acceptance_seconds between 5 and 86400),
  radius_meters integer check (radius_meters > 0),
  ranking_weights jsonb not null default '{"eta":0.4,"price":0.25,"punctuality":0.2,"acceptanceRate":0.1,"co2":0.05}'::jsonb,
  qualification_rules jsonb not null default '[]'::jsonb,
  escalation_rules jsonb not null default '[]'::jsonb,
  state text not null default 'draft' check (state in ('draft','published','retired')),
  checksum text not null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (dispatch_policy_id, version),
  foreign key (organization_id, dispatch_policy_id) references configuration.dispatch_policies(organization_id, id) on delete cascade
);

alter table app.transport_orders
  add constraint transport_orders_workflow_version_fk foreign key (organization_id, workflow_version_id)
    references configuration.workflow_versions(organization_id, id),
  add constraint transport_orders_dispatch_policy_version_fk foreign key (organization_id, dispatch_policy_version_id)
    references configuration.dispatch_policy_versions(organization_id, id);

create table configuration.industry_packs (
  id uuid primary key default gen_random_uuid(),
  key text not null unique,
  name text not null,
  version integer not null,
  definition jsonb not null,
  created_at timestamptz not null default now()
);

create table configuration.organization_modules (
  organization_id uuid not null references app.organizations(id) on delete cascade,
  module_key text not null,
  enabled boolean not null default true,
  configuration jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (organization_id, module_key)
);

create table dispatch.dispatch_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  policy_version_id uuid not null,
  strategy dispatch.strategy not null,
  status dispatch.run_status not null default 'pending',
  attempt_number integer not null default 1 check (attempt_number > 0),
  current_wave integer not null default 1 check (current_wave > 0),
  started_at timestamptz,
  completed_at timestamptz,
  failure_code text,
  metrics jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (transport_order_id, attempt_number),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, policy_version_id) references configuration.dispatch_policy_versions(organization_id, id)
);
create trigger dispatch_runs_touch_updated_at before update on dispatch.dispatch_runs for each row execute function app.touch_updated_at();

create table dispatch.dispatch_candidates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  dispatch_run_id uuid not null,
  driver_id uuid,
  vehicle_id uuid,
  carrier_id uuid,
  qualified boolean not null,
  qualification_results jsonb not null default '[]'::jsonb,
  score numeric(12,6),
  ranking_breakdown jsonb not null default '{}'::jsonb,
  rank integer,
  calculated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique nulls not distinct (dispatch_run_id, driver_id, vehicle_id, carrier_id),
  check ((qualified and score is not null) or (not qualified and score is null)),
  check (num_nonnulls(driver_id, carrier_id) = 1),
  foreign key (organization_id, dispatch_run_id) references dispatch.dispatch_runs(organization_id, id) on delete cascade,
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id),
  foreign key (organization_id, vehicle_id) references fleet.vehicles(organization_id, id),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id)
);
create index dispatch_candidates_rank_idx on dispatch.dispatch_candidates(dispatch_run_id, qualified desc, rank asc);

create table dispatch.dispatch_offers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  dispatch_run_id uuid not null,
  transport_order_id uuid not null,
  wave_number integer not null default 1,
  status dispatch.offer_status not null default 'pending',
  version bigint not null default 0,
  offered_price_minor bigint,
  currency_code text check (currency_code is null or currency_code ~ '^[A-Z]{3}$'),
  active_from timestamptz,
  expires_at timestamptz not null,
  accepted_at timestamptz,
  accepted_by_driver_id uuid,
  accepted_by_carrier_id uuid,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  check (expires_at > created_at),
  foreign key (organization_id, dispatch_run_id) references dispatch.dispatch_runs(organization_id, id) on delete cascade,
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, accepted_by_driver_id) references fleet.drivers(organization_id, id),
  foreign key (organization_id, accepted_by_carrier_id) references fleet.carriers(organization_id, id)
);
create index dispatch_offers_active_idx on dispatch.dispatch_offers(organization_id, expires_at) where status = 'active';
create trigger dispatch_offers_touch_updated_at before update on dispatch.dispatch_offers for each row execute function app.touch_updated_at();

create table dispatch.offer_recipients (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  offer_id uuid not null,
  candidate_id uuid not null,
  driver_id uuid,
  carrier_id uuid,
  status text not null default 'sent' check (status in ('queued','sent','viewed','accepted','rejected','expired','withdrawn')),
  sent_at timestamptz,
  viewed_at timestamptz,
  responded_at timestamptz,
  rejection_code text,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique nulls not distinct (offer_id, driver_id, carrier_id),
  check (num_nonnulls(driver_id, carrier_id) = 1),
  foreign key (organization_id, offer_id) references dispatch.dispatch_offers(organization_id, id) on delete cascade,
  foreign key (organization_id, candidate_id) references dispatch.dispatch_candidates(organization_id, id) on delete cascade,
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id)
);

create table dispatch.assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  dispatch_run_id uuid,
  offer_id uuid,
  driver_id uuid,
  vehicle_id uuid,
  trailer_id uuid,
  carrier_id uuid,
  status dispatch.assignment_status not null default 'active',
  assignment_version bigint not null default 1,
  assigned_at timestamptz not null default now(),
  accepted_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  cancellation_reason text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  check (num_nonnulls(driver_id, carrier_id) >= 1),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, dispatch_run_id) references dispatch.dispatch_runs(organization_id, id),
  foreign key (organization_id, offer_id) references dispatch.dispatch_offers(organization_id, id),
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id),
  foreign key (organization_id, vehicle_id) references fleet.vehicles(organization_id, id),
  foreign key (organization_id, trailer_id) references fleet.trailers(organization_id, id),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id)
);
create unique index assignments_one_active_per_transport_uidx on dispatch.assignments(transport_order_id) where status = 'active';
create trigger assignments_touch_updated_at before update on dispatch.assignments for each row execute function app.touch_updated_at();

create table dispatch.dispatch_escalations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  dispatch_run_id uuid not null,
  step_number integer not null,
  action_code text not null,
  status text not null default 'pending' check (status in ('pending','executing','completed','failed','cancelled')),
  scheduled_at timestamptz not null,
  executed_at timestamptz,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (dispatch_run_id, step_number),
  foreign key (organization_id, dispatch_run_id) references dispatch.dispatch_runs(organization_id, id) on delete cascade
);

commit;
