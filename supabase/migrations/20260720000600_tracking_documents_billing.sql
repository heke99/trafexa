begin;

create table tracking.driver_positions (
  id bigint generated always as identity primary key,
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid not null,
  assignment_id uuid,
  position geography(point, 4326) not null,
  heading smallint check (heading between 0 and 359),
  speed_kmh numeric(7,2) check (speed_kmh >= 0),
  accuracy_m numeric(8,2),
  source text not null default 'mobile',
  device_id text,
  occurred_at timestamptz not null,
  received_at timestamptz not null default now(),
  is_suspected_spoofing boolean not null default false,
  metadata jsonb not null default '{}'::jsonb,
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id) on delete cascade,
  foreign key (organization_id, assignment_id) references dispatch.assignments(organization_id, id) on delete set null
);
create index driver_positions_driver_time_idx on tracking.driver_positions(driver_id, occurred_at desc);
create index driver_positions_position_gix on tracking.driver_positions using gist(position);

create table tracking.tracking_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  assignment_id uuid,
  event_type text not null,
  client_event_id text,
  device_id text,
  sequence_number bigint,
  occurred_at_device timestamptz,
  received_at_server timestamptz not null default now(),
  payload_version integer not null default 1,
  sync_status text not null default 'accepted' check (sync_status in ('accepted','rejected','superseded','duplicate')),
  payload jsonb not null default '{}'::jsonb,
  unique nulls not distinct (organization_id, device_id, client_event_id),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, assignment_id) references dispatch.assignments(organization_id, id) on delete set null
);

create table tracking.geofences (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid,
  stop_id uuid,
  name text not null,
  geometry geography(polygon, 4326) not null,
  trigger_on_enter boolean not null default true,
  trigger_on_exit boolean not null default false,
  created_at timestamptz not null default now(),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, stop_id) references app.stops(organization_id, id) on delete cascade
);
create index geofences_geometry_gix on tracking.geofences using gist(geometry);

create table tracking.eta_updates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  stop_id uuid,
  estimated_arrival_at timestamptz not null,
  confidence numeric(5,4) check (confidence between 0 and 1),
  reason_code text,
  route_provider text,
  route_snapshot_id uuid,
  created_at timestamptz not null default now(),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, stop_id) references app.stops(organization_id, id) on delete cascade
);
create index eta_updates_transport_time_idx on tracking.eta_updates(transport_order_id, created_at desc);

create table tracking.route_snapshots (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  provider text not null,
  provider_route_id text,
  polyline text,
  distance_meters bigint,
  duration_seconds bigint,
  tolls_minor bigint,
  currency_code text,
  request_payload jsonb,
  response_metadata jsonb,
  calculated_at timestamptz not null default now(),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade
);

alter table tracking.eta_updates
  add constraint eta_updates_route_snapshot_fk foreign key (route_snapshot_id) references tracking.route_snapshots(id) on delete set null;

create table documents.document_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid,
  assignment_id uuid,
  document_type text not null,
  current_version integer not null default 1,
  original_language text,
  retention_until date,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, assignment_id) references dispatch.assignments(organization_id, id) on delete set null
);
create trigger document_records_touch_updated_at before update on documents.document_records for each row execute function app.touch_updated_at();

create table documents.document_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  document_id uuid not null,
  version integer not null check (version > 0),
  bucket text not null,
  object_path text not null,
  original_filename text not null,
  mime_type text not null,
  size_bytes bigint not null check (size_bytes >= 0),
  checksum_sha256 text not null,
  scan_status documents.scan_status not null default 'pending',
  uploaded_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique (document_id, version),
  unique (bucket, object_path),
  foreign key (organization_id, document_id) references documents.document_records(organization_id, id) on delete cascade
);

create table documents.proof_of_delivery (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  assignment_id uuid not null,
  recipient_name text,
  signature_document_id uuid,
  delivered_at timestamptz not null,
  delivery_position geography(point, 4326),
  barcode_value text,
  exception_code text,
  payload jsonb not null default '{}'::jsonb,
  submitted_by uuid references auth.users(id),
  submitted_at timestamptz not null default now(),
  unique (transport_order_id),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, assignment_id) references dispatch.assignments(organization_id, id),
  foreign key (organization_id, signature_document_id) references documents.document_records(organization_id, id)
);

create table documents.incidents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  assignment_id uuid,
  incident_type text not null,
  severity text not null check (severity in ('low','medium','high','critical')),
  description text,
  description_locale text,
  status text not null default 'open' check (status in ('open','investigating','resolved','dismissed')),
  occurred_at timestamptz not null,
  reported_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, assignment_id) references dispatch.assignments(organization_id, id) on delete set null
);

create table billing.rate_agreements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  customer_id uuid,
  carrier_id uuid,
  name text not null,
  agreement_type text not null check (agreement_type in ('customer','carrier')),
  currency_code text not null check (currency_code ~ '^[A-Z]{3}$'),
  active_version integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((agreement_type = 'customer' and customer_id is not null and carrier_id is null) or (agreement_type = 'carrier' and carrier_id is not null and customer_id is null)),
  foreign key (organization_id, customer_id) references app.customers(organization_id, id) on delete cascade,
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id) on delete cascade
);
create trigger rate_agreements_touch_updated_at before update on billing.rate_agreements for each row execute function app.touch_updated_at();

create table billing.rate_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  rate_agreement_id uuid not null references billing.rate_agreements(id) on delete cascade,
  version integer not null,
  valid_from timestamptz not null,
  valid_until timestamptz,
  rules jsonb not null,
  state text not null default 'draft' check (state in ('draft','published','retired')),
  checksum text not null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (rate_agreement_id, version),
  unique (organization_id, id),
  check (valid_until is null or valid_until > valid_from)
);

create table billing.charge_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  rate_version_id uuid,
  flow_type text not null check (flow_type in ('customer_charge','carrier_compensation')),
  charge_code text not null,
  description text not null,
  quantity numeric(18,6) not null,
  unit_amount_minor bigint not null,
  total_amount_minor bigint not null,
  currency_code text not null check (currency_code ~ '^[A-Z]{3}$'),
  tax_code text,
  calculation_snapshot jsonb not null,
  created_at timestamptz not null default now(),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, rate_version_id) references billing.rate_versions(organization_id, id)
);

create table billing.customer_invoice_bases (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  customer_id uuid not null,
  status text not null default 'draft' check (status in ('draft','ready','approved','exported','invoiced','cancelled')),
  currency_code text not null,
  total_excluding_tax_minor bigint not null default 0,
  tax_minor bigint not null default 0,
  total_including_tax_minor bigint not null default 0,
  source_period_start date,
  source_period_end date,
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, customer_id) references app.customers(organization_id, id)
);
create trigger customer_invoice_bases_touch_updated_at before update on billing.customer_invoice_bases for each row execute function app.touch_updated_at();

create table billing.carrier_settlements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  carrier_id uuid not null,
  status text not null default 'draft' check (status in ('draft','ready','approved','exported','paid','disputed','cancelled')),
  currency_code text not null,
  total_minor bigint not null default 0,
  period_start date,
  period_end date,
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id)
);
create trigger carrier_settlements_touch_updated_at before update on billing.carrier_settlements for each row execute function app.touch_updated_at();

create table billing.adjustments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  target_type text not null check (target_type in ('customer','carrier')),
  amount_minor bigint not null,
  currency_code text not null,
  reason_code text not null,
  description text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','applied')),
  created_by uuid references auth.users(id),
  approved_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id)
);

create table billing.disputes (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid,
  invoice_basis_id uuid references billing.customer_invoice_bases(id),
  carrier_settlement_id uuid references billing.carrier_settlements(id),
  status text not null default 'open' check (status in ('open','investigating','resolved','rejected')),
  reason_code text not null,
  description text,
  opened_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  check (num_nonnulls(transport_order_id, invoice_basis_id, carrier_settlement_id) = 1),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id)
);

create table app.notification_templates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  event_type text not null,
  channel text not null check (channel in ('realtime','push','sms','email')),
  locale text not null,
  version integer not null,
  subject_template text,
  body_template text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, event_type, channel, locale, version)
);

create table app.notification_deliveries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  user_id uuid references auth.users(id),
  recipient_address text,
  event_type text not null,
  channel text not null,
  locale text not null,
  status integration.delivery_status not null default 'pending',
  attempt_count integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  payload jsonb not null,
  created_at timestamptz not null default now(),
  delivered_at timestamptz
);

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types) values
  ('transport-documents','transport-documents',false,52428800,array['application/pdf','image/jpeg','image/png','text/plain']),
  ('proof-of-delivery','proof-of-delivery',false,52428800,array['application/pdf','image/jpeg','image/png']),
  ('incident-photos','incident-photos',false,26214400,array['image/jpeg','image/png']),
  ('driver-certificates','driver-certificates',false,26214400,array['application/pdf','image/jpeg','image/png']),
  ('vehicle-documents','vehicle-documents',false,26214400,array['application/pdf','image/jpeg','image/png']),
  ('customer-exports','customer-exports',false,104857600,array['application/zip','text/csv','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])
on conflict (id) do nothing;

commit;
