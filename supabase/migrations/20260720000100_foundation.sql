begin;

create extension if not exists pgcrypto;
create extension if not exists postgis;

create schema if not exists app;
create schema if not exists fleet;
create schema if not exists dispatch;
create schema if not exists tracking;
create schema if not exists documents;
create schema if not exists billing;
create schema if not exists integration;
create schema if not exists audit;
create schema if not exists configuration;

revoke all on schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration from public;
grant usage on schema app, fleet, dispatch, tracking, documents, billing, integration, audit, configuration to authenticated, service_role;

create type app.organization_status as enum ('trial', 'active', 'suspended', 'cancelled');
create type app.transport_status as enum (
  'draft', 'confirmed', 'ready_for_dispatch', 'dispatching', 'assigned', 'accepted',
  'en_route_to_pickup', 'arrived_at_pickup', 'loading', 'loaded',
  'en_route_to_delivery', 'arrived_at_delivery', 'unloading', 'delivered',
  'proof_of_delivery_submitted', 'completed', 'cancelled', 'failed',
  'delivery_failed', 'returned', 'partially_completed'
);
create type app.stop_type as enum ('pickup', 'delivery', 'service', 'depot', 'break');
create type dispatch.strategy as enum (
  'direct_assignment', 'first_valid_acceptance', 'sequential_offer', 'wave_broadcast',
  'best_score_automatic', 'carrier_accepts_then_assigns_driver', 'lowest_valid_bid',
  'manual_selection', 'scheduled_route_assignment'
);
create type dispatch.run_status as enum ('pending', 'running', 'paused', 'completed', 'failed', 'cancelled');
create type dispatch.offer_status as enum ('pending', 'active', 'accepted', 'rejected', 'expired', 'withdrawn');
create type dispatch.assignment_status as enum ('active', 'completed', 'cancelled', 'reassigned');
create type integration.delivery_status as enum ('pending', 'processing', 'delivered', 'retrying', 'dead_letter', 'cancelled');
create type documents.scan_status as enum ('pending', 'clean', 'infected', 'failed', 'quarantined');

create or replace function app.touch_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function app.jwt_claims()
returns jsonb
language sql
stable
set search_path = pg_catalog
as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;

create or replace function app.jwt_role()
returns text
language sql
stable
set search_path = pg_catalog, app
as $$
  select coalesce(app.jwt_claims()->>'role', '')
$$;

create or replace function app.is_service_role()
returns boolean
language sql
stable
set search_path = pg_catalog, app
as $$
  select app.jwt_role() = 'service_role'
$$;

comment on schema app is 'Tenant, customer and transport core';
comment on schema dispatch is 'Qualification, offers and assignments';
comment on schema integration is 'API clients, idempotency, outbox and webhook delivery';

commit;
