begin;

-- Enable RLS on every tenant-owned table.
do $$
declare
  r record;
begin
  for r in
    select schemaname, tablename
    from pg_tables
    where schemaname in ('app','fleet','dispatch','tracking','documents','billing','integration','audit','configuration')
      and tablename not in ('permissions','allowed_transport_transitions','industry_packs')
  loop
    execute format('alter table %I.%I enable row level security', r.schemaname, r.tablename);
    execute format('alter table %I.%I force row level security', r.schemaname, r.tablename);
  end loop;
end $$;

alter table app.permissions enable row level security;
alter table app.allowed_transport_transitions enable row level security;
alter table configuration.industry_packs enable row level security;

create policy permissions_authenticated_read on app.permissions for select to authenticated using (true);
create policy transitions_authenticated_read on app.allowed_transport_transitions for select to authenticated using (true);
create policy industry_packs_authenticated_read on configuration.industry_packs for select to authenticated using (true);

create policy organizations_member_read on app.organizations for select to authenticated using (app.is_organization_member(id));
create policy organizations_admin_update on app.organizations for update to authenticated using (app.has_permission(id,'organization.manage')) with check (app.has_permission(id,'organization.manage'));

create policy organization_units_member_read on app.organization_units for select to authenticated using (app.is_organization_member(organization_id));
create policy organization_units_admin_write on app.organization_units for all to authenticated using (app.has_permission(organization_id,'organization.manage')) with check (app.has_permission(organization_id,'organization.manage'));

create policy roles_member_read on app.roles for select to authenticated using (organization_id is null or app.is_organization_member(organization_id));
create policy roles_admin_write on app.roles for all to authenticated using (organization_id is not null and app.has_permission(organization_id,'members.manage')) with check (organization_id is not null and app.has_permission(organization_id,'members.manage'));
create policy role_permissions_member_read on app.role_permissions for select to authenticated using (exists(select 1 from app.roles r where r.id=role_id and (r.organization_id is null or app.is_organization_member(r.organization_id))));
create policy role_permissions_admin_write on app.role_permissions for all to authenticated using (exists(select 1 from app.roles r where r.id=role_id and r.organization_id is not null and app.has_permission(r.organization_id,'members.manage'))) with check (exists(select 1 from app.roles r where r.id=role_id and r.organization_id is not null and app.has_permission(r.organization_id,'members.manage')));

create policy organization_members_member_read on app.organization_members for select to authenticated using (app.is_organization_member(organization_id));
create policy organization_members_admin_write on app.organization_members for all to authenticated using (app.has_permission(organization_id,'members.manage')) with check (app.has_permission(organization_id,'members.manage'));
create policy member_roles_member_read on app.member_roles for select to authenticated using (exists(select 1 from app.organization_members m where m.id=member_id and app.is_organization_member(m.organization_id)));
create policy member_roles_admin_write on app.member_roles for all to authenticated using (exists(select 1 from app.organization_members m where m.id=member_id and app.has_permission(m.organization_id,'members.manage'))) with check (exists(select 1 from app.organization_members m where m.id=member_id and app.has_permission(m.organization_id,'members.manage')));
create policy support_access_org_admin_read on app.support_access_grants for select to authenticated using (app.has_permission(organization_id,'members.manage') or support_user_id=auth.uid());
create policy support_access_org_admin_write on app.support_access_grants for all to authenticated using (app.has_permission(organization_id,'members.manage')) with check (app.has_permission(organization_id,'members.manage'));

create policy subscriptions_org_read on app.subscriptions for select to authenticated using (app.has_permission(organization_id,'organization.manage'));
create policy entitlements_org_read on app.entitlements for select to authenticated using (app.is_organization_member(organization_id));
create policy number_sequences_no_direct_access on app.number_sequences for select to authenticated using (false);

-- Customer and transport core are read through tenant permission; mutations go through RPCs.
create policy customers_read on app.customers for select to authenticated using (app.has_permission(organization_id,'transport.read'));
create policy customers_write on app.customers for all to authenticated using (app.has_permission(organization_id,'transport.update')) with check (app.has_permission(organization_id,'transport.update'));
create policy locations_read on app.locations for select to authenticated using (app.has_permission(organization_id,'transport.read'));
create policy locations_write on app.locations for all to authenticated using (app.has_permission(organization_id,'transport.update')) with check (app.has_permission(organization_id,'transport.update'));
create policy transport_orders_read on app.transport_orders for select to authenticated using (app.has_permission(organization_id,'transport.read'));
create policy shipments_read on app.shipments for select to authenticated using (app.has_permission(organization_id,'transport.read'));
create policy stops_read on app.stops for select to authenticated using (app.has_permission(organization_id,'transport.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=stops.transport_order_id and a.status='active' and d.user_id=auth.uid()));
create policy transport_requirements_read on app.transport_requirements for select to authenticated using (app.has_permission(organization_id,'transport.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=transport_requirements.transport_order_id and a.status='active' and d.user_id=auth.uid()));
create policy transport_status_events_read on app.transport_status_events for select to authenticated using (app.has_permission(organization_id,'transport.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=transport_status_events.transport_order_id and d.user_id=auth.uid()));

-- Fleet.
create policy carriers_read on fleet.carriers for select to authenticated using (app.has_permission(organization_id,'fleet.read') or app.has_permission(organization_id,'dispatch.read'));
create policy carriers_write on fleet.carriers for all to authenticated using (app.has_permission(organization_id,'fleet.manage')) with check (app.has_permission(organization_id,'fleet.manage'));
create policy drivers_read on fleet.drivers for select to authenticated using (app.has_permission(organization_id,'fleet.read') or user_id=auth.uid());
create policy drivers_write on fleet.drivers for all to authenticated using (app.has_permission(organization_id,'fleet.manage')) with check (app.has_permission(organization_id,'fleet.manage'));
create policy vehicles_read on fleet.vehicles for select to authenticated using (app.has_permission(organization_id,'fleet.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.vehicle_id=vehicles.id and a.status='active' and d.user_id=auth.uid()));
create policy vehicles_write on fleet.vehicles for all to authenticated using (app.has_permission(organization_id,'fleet.manage')) with check (app.has_permission(organization_id,'fleet.manage'));
create policy trailers_read on fleet.trailers for select to authenticated using (app.has_permission(organization_id,'fleet.read'));
create policy trailers_write on fleet.trailers for all to authenticated using (app.has_permission(organization_id,'fleet.manage')) with check (app.has_permission(organization_id,'fleet.manage'));
create policy driver_availability_read on fleet.driver_availability for select to authenticated using (app.has_permission(organization_id,'fleet.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy driver_availability_own_write on fleet.driver_availability for all to authenticated using (exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()) or app.has_permission(organization_id,'fleet.manage')) with check (exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()) or app.has_permission(organization_id,'fleet.manage'));
create policy driver_shifts_read on fleet.driver_shifts for select to authenticated using (app.has_permission(organization_id,'fleet.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy driver_shifts_write on fleet.driver_shifts for all to authenticated using (exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()) or app.has_permission(organization_id,'fleet.manage')) with check (exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()) or app.has_permission(organization_id,'fleet.manage'));
create policy certifications_read on fleet.certifications for select to authenticated using (app.has_permission(organization_id,'fleet.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy certifications_write on fleet.certifications for all to authenticated using (app.has_permission(organization_id,'fleet.manage')) with check (app.has_permission(organization_id,'fleet.manage'));

-- Workflow/configuration.
create policy workflow_definitions_read on configuration.workflow_definitions for select to authenticated using (app.is_organization_member(organization_id));
create policy workflow_definitions_write on configuration.workflow_definitions for all to authenticated using (app.has_permission(organization_id,'organization.manage')) with check (app.has_permission(organization_id,'organization.manage'));
create policy workflow_versions_read on configuration.workflow_versions for select to authenticated using (app.is_organization_member(organization_id));
create policy workflow_versions_write on configuration.workflow_versions for all to authenticated using (app.has_permission(organization_id,'organization.manage')) with check (app.has_permission(organization_id,'organization.manage'));
create policy dispatch_policies_read on configuration.dispatch_policies for select to authenticated using (app.is_organization_member(organization_id));
create policy dispatch_policies_write on configuration.dispatch_policies for all to authenticated using (app.has_permission(organization_id,'dispatch.manage')) with check (app.has_permission(organization_id,'dispatch.manage'));
create policy dispatch_policy_versions_read on configuration.dispatch_policy_versions for select to authenticated using (app.is_organization_member(organization_id));
create policy dispatch_policy_versions_write on configuration.dispatch_policy_versions for all to authenticated using (app.has_permission(organization_id,'dispatch.manage')) with check (app.has_permission(organization_id,'dispatch.manage'));
create policy organization_modules_read on configuration.organization_modules for select to authenticated using (app.is_organization_member(organization_id));
create policy organization_modules_write on configuration.organization_modules for all to authenticated using (app.has_permission(organization_id,'organization.manage')) with check (app.has_permission(organization_id,'organization.manage'));

-- Dispatch writes are RPC-only.
create policy dispatch_runs_read on dispatch.dispatch_runs for select to authenticated using (app.has_permission(organization_id,'dispatch.read'));
create policy dispatch_candidates_read on dispatch.dispatch_candidates for select to authenticated using (app.has_permission(organization_id,'dispatch.read'));
create policy dispatch_offers_read on dispatch.dispatch_offers for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from dispatch.offer_recipients r join fleet.drivers d on d.organization_id=r.organization_id and d.id=r.driver_id where r.offer_id=dispatch_offers.id and d.user_id=auth.uid()));
create policy offer_recipients_read on dispatch.offer_recipients for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy assignments_read on dispatch.assignments for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy dispatch_escalations_read on dispatch.dispatch_escalations for select to authenticated using (app.has_permission(organization_id,'dispatch.read'));

-- Tracking: drivers may submit their own positions; dispatchers may read.
create policy driver_positions_read on tracking.driver_positions for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid()));
create policy driver_positions_insert on tracking.driver_positions for insert to authenticated with check (exists(select 1 from fleet.drivers d where d.id=driver_id and d.user_id=auth.uid() and d.organization_id=organization_id));
create policy tracking_events_read on tracking.tracking_events for select to authenticated using (app.has_permission(organization_id,'transport.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.id=tracking_events.assignment_id and d.user_id=auth.uid()));
create policy tracking_events_insert on tracking.tracking_events for insert to authenticated with check (exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.id=assignment_id and a.status='active' and d.user_id=auth.uid()));
create policy geofences_read on tracking.geofences for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=geofences.transport_order_id and a.status='active' and d.user_id=auth.uid()));
create policy eta_updates_read on tracking.eta_updates for select to authenticated using (app.has_permission(organization_id,'transport.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=eta_updates.transport_order_id and a.status='active' and d.user_id=auth.uid()));
create policy route_snapshots_read on tracking.route_snapshots for select to authenticated using (app.has_permission(organization_id,'dispatch.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=route_snapshots.transport_order_id and a.status='active' and d.user_id=auth.uid()));

-- Documents.
create policy document_records_read on documents.document_records for select to authenticated using (app.has_permission(organization_id,'documents.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.transport_order_id=document_records.transport_order_id and d.user_id=auth.uid()));
create policy document_records_write on documents.document_records for all to authenticated using (app.has_permission(organization_id,'documents.manage')) with check (app.has_permission(organization_id,'documents.manage'));
create policy document_versions_read on documents.document_versions for select to authenticated using (app.has_permission(organization_id,'documents.read') or exists(select 1 from documents.document_records dr join dispatch.assignments a on a.transport_order_id=dr.transport_order_id join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where dr.id=document_versions.document_id and d.user_id=auth.uid()));
create policy document_versions_write on documents.document_versions for all to authenticated using (app.has_permission(organization_id,'documents.manage')) with check (app.has_permission(organization_id,'documents.manage'));
create policy proof_of_delivery_read on documents.proof_of_delivery for select to authenticated using (app.has_permission(organization_id,'documents.read') or exists(select 1 from dispatch.assignments a join fleet.drivers d on d.organization_id=a.organization_id and d.id=a.driver_id where a.id=proof_of_delivery.assignment_id and d.user_id=auth.uid()));
create policy incidents_read on documents.incidents for select to authenticated using (app.has_permission(organization_id,'documents.read') or reported_by=auth.uid());
create policy incidents_insert on documents.incidents for insert to authenticated with check (reported_by=auth.uid() or app.has_permission(organization_id,'documents.manage'));
create policy incidents_update on documents.incidents for update to authenticated using (app.has_permission(organization_id,'documents.manage')) with check (app.has_permission(organization_id,'documents.manage'));

-- Billing.
create policy rate_agreements_read on billing.rate_agreements for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy rate_agreements_write on billing.rate_agreements for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy rate_versions_read on billing.rate_versions for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy rate_versions_write on billing.rate_versions for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy charge_lines_read on billing.charge_lines for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy charge_lines_write on billing.charge_lines for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy invoice_bases_read on billing.customer_invoice_bases for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy invoice_bases_write on billing.customer_invoice_bases for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy carrier_settlements_read on billing.carrier_settlements for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy carrier_settlements_write on billing.carrier_settlements for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy adjustments_read on billing.adjustments for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy adjustments_write on billing.adjustments for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));
create policy disputes_read on billing.disputes for select to authenticated using (app.has_permission(organization_id,'billing.read'));
create policy disputes_write on billing.disputes for all to authenticated using (app.has_permission(organization_id,'billing.manage')) with check (app.has_permission(organization_id,'billing.manage'));

-- Notifications.
create policy notification_templates_read on app.notification_templates for select to authenticated using (app.is_organization_member(organization_id));
create policy notification_templates_write on app.notification_templates for all to authenticated using (app.has_permission(organization_id,'organization.manage')) with check (app.has_permission(organization_id,'organization.manage'));
create policy notification_deliveries_read on app.notification_deliveries for select to authenticated using (user_id=auth.uid() or app.has_permission(organization_id,'organization.manage'));

-- Integration and audit.
create policy api_credentials_read on integration.api_credentials for select to authenticated using (app.has_permission(organization_id,'integration.manage'));
create policy api_credentials_write on integration.api_credentials for all to authenticated using (app.has_permission(organization_id,'integration.manage')) with check (app.has_permission(organization_id,'integration.manage'));
create policy idempotency_records_no_user_read on integration.idempotency_records for select to authenticated using (false);
create policy domain_events_read on integration.domain_events for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy webhook_subscriptions_read on integration.webhook_subscriptions for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy webhook_subscriptions_write on integration.webhook_subscriptions for all to authenticated using (app.has_permission(organization_id,'integration.manage')) with check (app.has_permission(organization_id,'integration.manage'));
create policy webhook_deliveries_read on integration.webhook_deliveries for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy adapter_configurations_read on integration.adapter_configurations for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy adapter_configurations_write on integration.adapter_configurations for all to authenticated using (app.has_permission(organization_id,'integration.manage')) with check (app.has_permission(organization_id,'integration.manage'));
create policy import_jobs_read on integration.import_jobs for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy import_jobs_write on integration.import_jobs for all to authenticated using (app.has_permission(organization_id,'integration.manage')) with check (app.has_permission(organization_id,'integration.manage'));
create policy export_jobs_read on integration.export_jobs for select to authenticated using (app.has_permission(organization_id,'integration.read'));
create policy export_jobs_write on integration.export_jobs for all to authenticated using (app.has_permission(organization_id,'integration.manage')) with check (app.has_permission(organization_id,'integration.manage'));
create policy audit_log_read on audit.audit_log for select to authenticated using (organization_id is not null and app.has_permission(organization_id,'audit.read'));

-- Safe API projections omit credential material.
create or replace view integration.webhook_subscriptions_public with (security_invoker=true) as
select id,organization_id,url,event_types,secret_version,is_active,timeout_ms,created_by,created_at,updated_at
from integration.webhook_subscriptions;
create or replace view integration.api_credentials_public with (security_invoker=true) as
select id,organization_id,name,key_prefix,scopes,rate_limit_per_minute,status,last_used_at,expires_at,created_by,created_at,revoked_at
from integration.api_credentials;
create or replace view integration.adapter_status with (security_invoker=true) as
select id,organization_id,adapter_type,name,state,mapping_version,last_healthcheck_at,last_error,created_at,updated_at
from integration.adapter_configurations;

-- Privileges: RLS plus explicit grants. Critical writes remain RPC-only.
grant select on all tables in schema app, fleet, dispatch, tracking, documents, billing, configuration, audit to authenticated;
grant select on integration.domain_events,integration.webhook_deliveries,integration.import_jobs,integration.export_jobs to authenticated;
grant select on integration.webhook_subscriptions_public,integration.api_credentials_public,integration.adapter_status to authenticated;
grant insert,update,delete on app.customers,app.locations,app.organization_units,app.organization_members,app.member_roles,app.roles,app.role_permissions,app.support_access_grants,app.notification_templates to authenticated;
grant insert,update,delete on fleet.carriers,fleet.drivers,fleet.vehicles,fleet.trailers,fleet.driver_availability,fleet.driver_shifts,fleet.certifications to authenticated;
grant insert on tracking.driver_positions,tracking.tracking_events to authenticated;
grant insert,update on documents.document_records,documents.document_versions,documents.incidents to authenticated;
grant insert,update,delete on billing.rate_agreements,billing.rate_versions,billing.charge_lines,billing.customer_invoice_bases,billing.carrier_settlements,billing.adjustments,billing.disputes to authenticated;
grant insert,update,delete on configuration.workflow_definitions,configuration.workflow_versions,configuration.dispatch_policies,configuration.dispatch_policy_versions,configuration.organization_modules to authenticated;
grant insert,update,delete on integration.webhook_subscriptions,integration.api_credentials,integration.adapter_configurations,integration.import_jobs,integration.export_jobs to authenticated;
grant usage,select on all sequences in schema tracking to authenticated;

-- Storage path convention: {organization_id}/{resource_id}/{filename}.
create or replace function app.storage_object_organization_id(p_name text)
returns uuid
language plpgsql
immutable
set search_path = pg_catalog
as $$
declare v_first text;
begin
  v_first := split_part(p_name,'/',1);
  if v_first ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then return v_first::uuid; end if;
  return null;
end;
$$;

create policy storage_tenant_read on storage.objects for select to authenticated
using (bucket_id in ('transport-documents','proof-of-delivery','incident-photos','driver-certificates','vehicle-documents','customer-exports') and app.is_organization_member(app.storage_object_organization_id(name)));
create policy storage_document_write on storage.objects for insert to authenticated
with check (bucket_id in ('transport-documents','proof-of-delivery','incident-photos','driver-certificates','vehicle-documents') and app.has_permission(app.storage_object_organization_id(name),'documents.manage'));
create policy storage_export_write on storage.objects for insert to authenticated
with check (bucket_id='customer-exports' and app.has_permission(app.storage_object_organization_id(name),'integration.manage'));
create policy storage_document_update on storage.objects for update to authenticated
using (app.has_permission(app.storage_object_organization_id(name),'documents.manage'))
with check (app.has_permission(app.storage_object_organization_id(name),'documents.manage'));
create policy storage_document_delete on storage.objects for delete to authenticated
using (app.has_permission(app.storage_object_organization_id(name),'documents.manage'));

-- Realtime publications only expose rows after RLS authorization.
do $$ begin
  alter publication supabase_realtime add table app.transport_orders;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table app.transport_status_events;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table dispatch.dispatch_offers;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table dispatch.assignments;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table tracking.eta_updates;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table app.notification_deliveries;
exception when duplicate_object then null; end $$;

commit;
