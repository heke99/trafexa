begin;

create table app.organizations (
  id uuid primary key default gen_random_uuid(),
  legal_name text not null,
  trading_name text,
  registration_number text,
  tax_number text,
  country_code text not null default 'SE' check (country_code ~ '^[A-Z]{2}$'),
  default_locale text not null default 'sv-SE',
  fallback_locale text not null default 'en-GB',
  timezone text not null default 'Europe/Stockholm',
  currency_code text not null default 'SEK' check (currency_code ~ '^[A-Z]{3}$'),
  measurement_system text not null default 'metric' check (measurement_system in ('metric', 'imperial')),
  force_default_locale boolean not null default false,
  status app.organization_status not null default 'trial',
  data_region text not null default 'eu',
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index organizations_registration_country_uidx on app.organizations(country_code, registration_number) where registration_number is not null;
create trigger organizations_touch_updated_at before update on app.organizations for each row execute function app.touch_updated_at();

create table app.organization_units (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  parent_id uuid references app.organization_units(id) on delete set null,
  unit_type text not null check (unit_type in ('company', 'region', 'depot', 'terminal', 'department')),
  name text not null,
  timezone text,
  geometry geography(multipolygon, 4326),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id)
);
create trigger organization_units_touch_updated_at before update on app.organization_units for each row execute function app.touch_updated_at();

create table app.roles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references app.organizations(id) on delete cascade,
  key text not null,
  name text not null,
  is_system boolean not null default false,
  created_at timestamptz not null default now(),
  unique nulls not distinct (organization_id, key)
);

create table app.permissions (
  key text primary key,
  description text not null,
  category text not null,
  created_at timestamptz not null default now()
);

create table app.role_permissions (
  role_id uuid not null references app.roles(id) on delete cascade,
  permission_key text not null references app.permissions(key) on delete cascade,
  primary key (role_id, permission_key)
);

create table app.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  preferred_locale text,
  status text not null default 'active' check (status in ('invited', 'active', 'suspended', 'removed')),
  default_unit_id uuid references app.organization_units(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, user_id),
  unique (organization_id, id)
);
create index organization_members_user_idx on app.organization_members(user_id, status);
create trigger organization_members_touch_updated_at before update on app.organization_members for each row execute function app.touch_updated_at();

create table app.member_roles (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references app.organization_members(id) on delete cascade,
  role_id uuid not null references app.roles(id) on delete cascade,
  unit_id uuid references app.organization_units(id) on delete cascade,
  valid_from timestamptz not null default now(),
  valid_until timestamptz,
  unique nulls not distinct (member_id, role_id, unit_id)
);

create table app.support_access_grants (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  support_user_id uuid not null references auth.users(id) on delete cascade,
  granted_by uuid not null references auth.users(id),
  reason text not null,
  permissions text[] not null default array['transport.read','dispatch.read','integration.read'],
  valid_from timestamptz not null default now(),
  valid_until timestamptz not null,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (valid_until > valid_from)
);

create table app.subscriptions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null unique references app.organizations(id) on delete cascade,
  plan_key text not null,
  status text not null check (status in ('trialing', 'active', 'past_due', 'paused', 'cancelled')),
  current_period_start timestamptz,
  current_period_end timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger subscriptions_touch_updated_at before update on app.subscriptions for each row execute function app.touch_updated_at();

create table app.entitlements (
  organization_id uuid not null references app.organizations(id) on delete cascade,
  key text not null,
  enabled boolean not null default true,
  limit_value bigint,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (organization_id, key)
);
create trigger entitlements_touch_updated_at before update on app.entitlements for each row execute function app.touch_updated_at();

create or replace function app.is_organization_member(p_organization_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, app
as $$
  select app.is_service_role() or exists (
    select 1
    from app.organization_members m
    where m.organization_id = p_organization_id
      and m.user_id = auth.uid()
      and m.status = 'active'
  )
$$;

create or replace function app.has_permission(p_organization_id uuid, p_permission text)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, app
as $$
  select app.is_service_role()
    or exists (
      select 1
      from app.organization_members m
      join app.member_roles mr on mr.member_id = m.id
      join app.role_permissions rp on rp.role_id = mr.role_id
      where m.organization_id = p_organization_id
        and m.user_id = auth.uid()
        and m.status = 'active'
        and rp.permission_key = p_permission
        and mr.valid_from <= now()
        and (mr.valid_until is null or mr.valid_until > now())
    )
    or exists (
      select 1 from app.support_access_grants g
      where g.organization_id = p_organization_id
        and g.support_user_id = auth.uid()
        and g.valid_from <= now()
        and g.valid_until > now()
        and g.revoked_at is null
        and p_permission = any(g.permissions)
    )
$$;

create or replace function app.require_permission(p_organization_id uuid, p_permission text)
returns void
language plpgsql
stable
security definer
set search_path = pg_catalog, app
as $$
begin
  if not app.has_permission(p_organization_id, p_permission) then
    raise exception 'permission_denied:%', p_permission using errcode = '42501';
  end if;
end;
$$;

insert into app.permissions(key, description, category) values
  ('organization.manage', 'Manage organization and regional settings', 'organization'),
  ('members.manage', 'Invite users and assign roles', 'organization'),
  ('transport.read', 'Read transport orders', 'transport'),
  ('transport.create', 'Create transport orders', 'transport'),
  ('transport.update', 'Update transport orders', 'transport'),
  ('transport.cancel', 'Cancel transport orders', 'transport'),
  ('transport.correct_status', 'Create status corrections', 'transport'),
  ('dispatch.read', 'Read dispatch runs and offers', 'dispatch'),
  ('dispatch.manage', 'Start, stop and configure dispatch', 'dispatch'),
  ('dispatch.direct_assign', 'Directly assign resources', 'dispatch'),
  ('fleet.read', 'Read drivers and vehicles', 'fleet'),
  ('fleet.manage', 'Manage drivers, vehicles and certifications', 'fleet'),
  ('documents.read', 'Read transport documents', 'documents'),
  ('documents.manage', 'Upload and manage transport documents', 'documents'),
  ('billing.read', 'Read financial bases and settlements', 'billing'),
  ('billing.manage', 'Manage rates, corrections and approvals', 'billing'),
  ('integration.read', 'Read integrations and delivery status', 'integration'),
  ('integration.manage', 'Manage API clients, adapters and webhooks', 'integration'),
  ('audit.read', 'Read immutable audit history', 'audit')
on conflict (key) do nothing;

insert into app.roles(organization_id, key, name, is_system) values
  (null, 'platform_superadmin', 'Platform Superadmin', true),
  (null, 'platform_support', 'Platform Support', true),
  (null, 'tenant_owner', 'Tenant Owner', true),
  (null, 'tenant_admin', 'Tenant Admin', true),
  (null, 'operations_manager', 'Operations Manager', true),
  (null, 'dispatcher', 'Dispatcher', true),
  (null, 'route_planner', 'Route Planner', true),
  (null, 'carrier_admin', 'Carrier Admin', true),
  (null, 'carrier_dispatcher', 'Carrier Dispatcher', true),
  (null, 'driver', 'Driver', true),
  (null, 'customer_admin', 'Customer Admin', true),
  (null, 'customer_booker', 'Customer Booker', true),
  (null, 'warehouse_operator', 'Warehouse Operator', true),
  (null, 'finance', 'Finance', true),
  (null, 'auditor', 'Auditor', true),
  (null, 'read_only', 'Read Only', true),
  (null, 'integration_service', 'Integration Service', true)
on conflict do nothing;

with role_permissions_seed(role_key, permission_key) as (
  values
    ('tenant_owner','organization.manage'),('tenant_owner','members.manage'),('tenant_owner','transport.read'),('tenant_owner','transport.create'),('tenant_owner','transport.update'),('tenant_owner','transport.cancel'),('tenant_owner','transport.correct_status'),('tenant_owner','dispatch.read'),('tenant_owner','dispatch.manage'),('tenant_owner','dispatch.direct_assign'),('tenant_owner','fleet.read'),('tenant_owner','fleet.manage'),('tenant_owner','documents.read'),('tenant_owner','documents.manage'),('tenant_owner','billing.read'),('tenant_owner','billing.manage'),('tenant_owner','integration.read'),('tenant_owner','integration.manage'),('tenant_owner','audit.read'),
    ('tenant_admin','organization.manage'),('tenant_admin','members.manage'),('tenant_admin','transport.read'),('tenant_admin','transport.create'),('tenant_admin','transport.update'),('tenant_admin','dispatch.read'),('tenant_admin','dispatch.manage'),('tenant_admin','fleet.read'),('tenant_admin','fleet.manage'),('tenant_admin','documents.read'),('tenant_admin','documents.manage'),('tenant_admin','integration.read'),('tenant_admin','integration.manage'),
    ('operations_manager','transport.read'),('operations_manager','transport.create'),('operations_manager','transport.update'),('operations_manager','transport.cancel'),('operations_manager','dispatch.read'),('operations_manager','dispatch.manage'),('operations_manager','dispatch.direct_assign'),('operations_manager','fleet.read'),('operations_manager','documents.read'),('operations_manager','documents.manage'),
    ('dispatcher','transport.read'),('dispatcher','transport.create'),('dispatcher','transport.update'),('dispatcher','dispatch.read'),('dispatcher','dispatch.manage'),('dispatcher','dispatch.direct_assign'),('dispatcher','fleet.read'),('dispatcher','documents.read'),
    ('route_planner','transport.read'),('route_planner','transport.update'),('route_planner','dispatch.read'),('route_planner','fleet.read'),
    ('finance','transport.read'),('finance','billing.read'),('finance','billing.manage'),('finance','documents.read'),
    ('auditor','transport.read'),('auditor','dispatch.read'),('auditor','billing.read'),('auditor','integration.read'),('auditor','audit.read'),
    ('read_only','transport.read'),('read_only','dispatch.read'),('read_only','fleet.read'),('read_only','documents.read'),
    ('integration_service','transport.read'),('integration_service','transport.create'),('integration_service','transport.update'),('integration_service','integration.read')
)
insert into app.role_permissions(role_id, permission_key)
select r.id, s.permission_key
from role_permissions_seed s
join app.roles r on r.organization_id is null and r.key = s.role_key
on conflict do nothing;

commit;
