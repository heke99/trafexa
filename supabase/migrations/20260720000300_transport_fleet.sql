begin;

create table app.customers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  external_reference text,
  legal_name text not null,
  registration_number text,
  communication_locale text,
  billing_email text,
  settings jsonb not null default '{}'::jsonb,
  status text not null default 'active' check (status in ('active', 'inactive', 'blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, external_reference)
);
create trigger customers_touch_updated_at before update on app.customers for each row execute function app.touch_updated_at();

create table app.locations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  customer_id uuid,
  name text not null,
  address_line_1 text not null,
  address_line_2 text,
  postal_code text not null,
  city text not null,
  region text,
  country_code text not null check (country_code ~ '^[A-Z]{2}$'),
  timezone text not null,
  coordinates geography(point, 4326),
  access_instructions text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, customer_id) references app.customers(organization_id, id) on delete set null
);
create index locations_coordinates_gix on app.locations using gist(coordinates);
create trigger locations_touch_updated_at before update on app.locations for each row execute function app.touch_updated_at();

create table fleet.carriers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  legal_name text not null,
  registration_number text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'suspended', 'rejected')),
  service_areas geography(multipolygon, 4326),
  performance jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id)
);
create trigger carriers_touch_updated_at before update on fleet.carriers for each row execute function app.touch_updated_at();

create table fleet.drivers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  carrier_id uuid,
  user_id uuid references auth.users(id) on delete set null,
  employee_number text,
  display_name text not null,
  phone text,
  preferred_locale text,
  status text not null default 'active' check (status in ('active', 'inactive', 'suspended')),
  home_timezone text not null default 'Europe/Stockholm',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, employee_number),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id) on delete set null
);
create index drivers_user_idx on fleet.drivers(user_id) where user_id is not null;
create trigger drivers_touch_updated_at before update on fleet.drivers for each row execute function app.touch_updated_at();

create table fleet.vehicles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  carrier_id uuid,
  registration_number text not null,
  vehicle_type text not null,
  status text not null default 'active' check (status in ('active', 'maintenance', 'inactive', 'blocked')),
  capacity_kg numeric(12,3),
  capacity_m3 numeric(12,3),
  pallet_capacity integer,
  environmental_class text,
  capabilities jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, registration_number),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id) on delete set null
);
create trigger vehicles_touch_updated_at before update on fleet.vehicles for each row execute function app.touch_updated_at();

create table fleet.trailers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  carrier_id uuid,
  registration_number text not null,
  trailer_type text not null,
  status text not null default 'active' check (status in ('active', 'maintenance', 'inactive', 'blocked')),
  capabilities jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, registration_number),
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id) on delete set null
);
create trigger trailers_touch_updated_at before update on fleet.trailers for each row execute function app.touch_updated_at();

create table fleet.driver_availability (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid not null,
  available_from timestamptz not null,
  available_until timestamptz,
  status text not null check (status in ('available', 'busy', 'offline', 'break')),
  last_position geography(point, 4326),
  updated_at timestamptz not null default now(),
  unique (organization_id, driver_id),
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id) on delete cascade
);
create index driver_availability_position_gix on fleet.driver_availability using gist(last_position);

create table fleet.driver_shifts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid not null,
  started_at timestamptz not null,
  ended_at timestamptz,
  break_minutes integer not null default 0 check (break_minutes >= 0),
  status text not null default 'active' check (status in ('scheduled', 'active', 'completed', 'cancelled')),
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id) on delete cascade
);

create table fleet.certifications (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  driver_id uuid,
  vehicle_id uuid,
  carrier_id uuid,
  certification_type text not null,
  certificate_number text,
  valid_from date,
  valid_until date,
  verification_status text not null default 'pending' check (verification_status in ('pending', 'verified', 'rejected', 'expired')),
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  check (num_nonnulls(driver_id, vehicle_id, carrier_id) = 1),
  foreign key (organization_id, driver_id) references fleet.drivers(organization_id, id) on delete cascade,
  foreign key (organization_id, vehicle_id) references fleet.vehicles(organization_id, id) on delete cascade,
  foreign key (organization_id, carrier_id) references fleet.carriers(organization_id, id) on delete cascade
);

create table app.transport_orders (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  customer_id uuid not null,
  external_reference text,
  order_number text not null,
  transport_type text not null,
  service_level text not null default 'standard',
  priority integer not null default 50 check (priority between 0 and 100),
  status app.transport_status not null default 'draft',
  status_version bigint not null default 0,
  workflow_version_id uuid,
  dispatch_policy_version_id uuid,
  currency_code text not null check (currency_code ~ '^[A-Z]{3}$'),
  requested_pickup_at timestamptz,
  requested_delivery_at timestamptz,
  source text not null default 'manual',
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  cancelled_at timestamptz,
  unique (organization_id, id),
  unique (organization_id, order_number),
  unique (organization_id, source, external_reference),
  foreign key (organization_id, customer_id) references app.customers(organization_id, id)
);
create index transport_orders_status_idx on app.transport_orders(organization_id, status, created_at desc);
create trigger transport_orders_touch_updated_at before update on app.transport_orders for each row execute function app.touch_updated_at();

create table app.shipments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  reference text,
  package_count integer not null default 1 check (package_count > 0),
  weight_kg numeric(12,3),
  volume_m3 numeric(12,3),
  pallet_count integer,
  goods_description text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade
);

create table app.stops (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  location_id uuid not null,
  stop_type app.stop_type not null,
  sequence_number integer not null check (sequence_number > 0),
  window_start timestamptz,
  window_end timestamptz,
  service_minutes integer not null default 0 check (service_minutes >= 0),
  instructions text,
  instructions_locale text,
  status text not null default 'pending' check (status in ('pending', 'approaching', 'arrived', 'in_service', 'completed', 'skipped', 'failed')),
  actual_arrival_at timestamptz,
  actual_departure_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (transport_order_id, sequence_number),
  check (window_end is null or window_start is null or window_end >= window_start),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade,
  foreign key (organization_id, location_id) references app.locations(organization_id, id)
);
create trigger stops_touch_updated_at before update on app.stops for each row execute function app.touch_updated_at();

create table app.transport_requirements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  requirement_code text not null,
  requirement_value jsonb not null,
  is_hard_requirement boolean not null default true,
  created_at timestamptz not null default now(),
  unique (transport_order_id, requirement_code),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade
);

create table app.transport_status_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  transport_order_id uuid not null,
  from_status app.transport_status,
  to_status app.transport_status not null,
  version bigint not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  actor_type text not null,
  source text not null,
  reason_code text,
  payload jsonb not null default '{}'::jsonb,
  is_correction boolean not null default false,
  corrects_event_id uuid references app.transport_status_events(id),
  occurred_at timestamptz not null default now(),
  received_at timestamptz not null default now(),
  request_id text,
  correlation_id text,
  unique (transport_order_id, version),
  foreign key (organization_id, transport_order_id) references app.transport_orders(organization_id, id) on delete cascade
);
create index transport_status_events_timeline_idx on app.transport_status_events(transport_order_id, version);

create table app.allowed_transport_transitions (
  from_status app.transport_status not null,
  to_status app.transport_status not null,
  required_permission text,
  creates_invoice_basis boolean not null default false,
  primary key (from_status, to_status)
);

insert into app.allowed_transport_transitions(from_status,to_status,required_permission,creates_invoice_basis) values
  ('draft','confirmed','transport.update',false),('draft','cancelled','transport.cancel',false),
  ('confirmed','ready_for_dispatch','transport.update',false),('confirmed','cancelled','transport.cancel',false),
  ('ready_for_dispatch','dispatching','dispatch.manage',false),('ready_for_dispatch','cancelled','transport.cancel',false),
  ('dispatching','assigned','dispatch.manage',false),('dispatching','ready_for_dispatch','dispatch.manage',false),('dispatching','cancelled','transport.cancel',false),('dispatching','failed','dispatch.manage',false),
  ('assigned','accepted','dispatch.manage',false),('assigned','dispatching','dispatch.manage',false),('assigned','cancelled','transport.cancel',false),
  ('accepted','en_route_to_pickup',null,false),('accepted','cancelled','transport.cancel',false),
  ('en_route_to_pickup','arrived_at_pickup',null,false),('en_route_to_pickup','failed',null,false),('en_route_to_pickup','cancelled','transport.cancel',false),
  ('arrived_at_pickup','loading',null,false),('arrived_at_pickup','failed',null,false),('arrived_at_pickup','cancelled','transport.cancel',false),
  ('loading','loaded',null,false),('loading','failed',null,false),('loading','cancelled','transport.cancel',false),
  ('loaded','en_route_to_delivery',null,false),('loaded','returned',null,false),('loaded','failed',null,false),
  ('en_route_to_delivery','arrived_at_delivery',null,false),('en_route_to_delivery','delivery_failed',null,false),('en_route_to_delivery','returned',null,false),
  ('arrived_at_delivery','unloading',null,false),('arrived_at_delivery','delivery_failed',null,false),('arrived_at_delivery','returned',null,false),
  ('unloading','delivered',null,false),('unloading','partially_completed',null,false),('unloading','delivery_failed',null,false),
  ('delivered','proof_of_delivery_submitted',null,false),('delivered','completed','transport.update',true),
  ('proof_of_delivery_submitted','completed','transport.update',true),
  ('delivery_failed','returned',null,false),('delivery_failed','partially_completed',null,false),
  ('returned','completed','transport.update',true),
  ('partially_completed','proof_of_delivery_submitted',null,false),('partially_completed','completed','transport.update',true)
on conflict do nothing;

commit;
