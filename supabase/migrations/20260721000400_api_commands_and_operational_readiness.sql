begin;

-- Service-only audit helper that preserves the originating user or API credential.
create or replace function audit.write_log_as(
  p_organization_id uuid,
  p_actor_user_id uuid,
  p_api_credential_id uuid,
  p_action text,
  p_resource_type text,
  p_resource_id uuid,
  p_before_data jsonb default null,
  p_after_data jsonb default null,
  p_metadata jsonb default '{}'::jsonb,
  p_request_id text default null,
  p_correlation_id text default null
)
returns uuid
language plpgsql
security definer
set search_path=pg_catalog,audit,app
as $$
declare v_id uuid;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  insert into audit.audit_log(
    organization_id,actor_user_id,actor_type,action,resource_type,resource_id,
    request_id,correlation_id,before_data,after_data,metadata
  ) values (
    p_organization_id,p_actor_user_id,
    case when p_api_credential_id is null then 'user' else 'integration' end,
    p_action,p_resource_type,p_resource_id,p_request_id,p_correlation_id,
    p_before_data,p_after_data,
    coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('api_credential_id',p_api_credential_id)
  ) returning id into v_id;
  return v_id;
end;
$$;


create or replace function api.bootstrap_organization(
  p_actor_user_id uuid,p_legal_name text,p_trading_name text,p_registration_number text,
  p_country_code text default 'SE',p_locale text default 'sv-SE',p_timezone text default 'Europe/Stockholm',p_currency_code text default 'SEK'
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,audit
as $$
declare v_org app.organizations%rowtype; v_member app.organization_members%rowtype; v_owner_role_id uuid;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  if p_actor_user_id is null then raise exception 'authentication_required' using errcode='28000'; end if;
  if length(trim(p_legal_name))<2 then raise exception 'legal_name_required' using errcode='22023'; end if;
  if exists(select 1 from app.organization_members where user_id=p_actor_user_id and status='active') then
    raise exception 'user_already_has_workspace' using errcode='23505';
  end if;
  insert into app.organizations(legal_name,trading_name,registration_number,country_code,default_locale,timezone,currency_code,status)
  values(trim(p_legal_name),nullif(trim(p_trading_name),''),nullif(trim(p_registration_number),''),upper(p_country_code),p_locale,p_timezone,upper(p_currency_code),'trial') returning * into v_org;
  insert into app.organization_members(organization_id,user_id,preferred_locale,status)
  values(v_org.id,p_actor_user_id,p_locale,'active') returning * into v_member;
  select id into v_owner_role_id from app.roles where role_scope='tenant_template' and key='tenant_owner';
  if v_owner_role_id is null then raise exception 'tenant_owner_role_missing'; end if;
  insert into app.member_roles(organization_id,member_id,role_id,assigned_by) values(v_org.id,v_member.id,v_owner_role_id,p_actor_user_id);
  insert into app.subscriptions(organization_id,plan_key,status,current_period_start,current_period_end)
  values(v_org.id,'trial','trialing',now(),now()+interval '30 days');
  insert into app.entitlements(organization_id,key,enabled) values
    (v_org.id,'transport_core',true),(v_org.id,'dispatch',true),(v_org.id,'driver_mobile',true),(v_org.id,'api',true),(v_org.id,'webhooks',true);
  perform audit.write_log_as(v_org.id,p_actor_user_id,null,'organization.created','organization',v_org.id,null,to_jsonb(v_org),jsonb_build_object('bootstrap',true));
  return jsonb_build_object('organization_id',v_org.id,'member_id',v_member.id,'status',v_org.status);
end;
$$;

create or replace function api.list_user_organizations(p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app
as $$
declare v_data jsonb;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',o.id,'legal_name',o.legal_name,'display_name',o.display_name,
    'default_locale',o.default_locale,'timezone',o.timezone,'currency_code',o.currency_code,
    'member_id',m.id,'member_status',m.status
  ) order by o.display_name),'[]'::jsonb)
  into v_data
  from app.organization_members m
  join app.organizations o on o.id=m.organization_id
  where m.user_id=p_actor_user_id and m.status='active' and o.status in ('trial','active');
  return jsonb_build_object('data',v_data);
end;
$$;

create or replace function api.create_api_key(
  p_organization_id uuid,p_name text,p_scopes text[],p_rate_limit_per_minute integer,
  p_expires_at timestamptz,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,integration,audit
as $$
declare v_key text; v_prefix text; v_row integration.api_credentials%rowtype;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'integration.manage') then
    raise exception 'permission_denied:integration.manage' using errcode='42501';
  end if;
  if coalesce(array_length(p_scopes,1),0)=0 then raise exception 'scopes_required' using errcode='22023'; end if;
  if exists(select 1 from unnest(p_scopes) s where s not in (
    '*','transport.read','transport.create','transport.update','transport.cancel',
    'dispatch.read','dispatch.manage','fleet.read','documents.read','documents.manage',
    'billing.read','billing.manage','integration.read','integration.manage'
  )) then raise exception 'invalid_scope' using errcode='22023'; end if;
  v_key:='tfk_live_'||encode(gen_random_bytes(32),'hex');
  v_prefix:=left(v_key,18);
  insert into integration.api_credentials(
    organization_id,name,key_prefix,secret_hash,scopes,rate_limit_per_minute,expires_at,created_by
  ) values (
    p_organization_id,trim(p_name),v_prefix,encode(digest(v_key,'sha256'),'hex'),p_scopes,
    greatest(10,least(coalesce(p_rate_limit_per_minute,600),10000)),p_expires_at,p_actor_user_id
  ) returning * into v_row;
  perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'api_key.created','api_credential',v_row.id,null,
    jsonb_build_object('id',v_row.id,'name',v_row.name,'key_prefix',v_row.key_prefix,'scopes',v_row.scopes),
    '{}'::jsonb,null,null);
  return jsonb_build_object('data',jsonb_build_object(
    'id',v_row.id,'name',v_row.name,'key_prefix',v_row.key_prefix,'scopes',v_row.scopes,
    'rate_limit_per_minute',v_row.rate_limit_per_minute,'expires_at',v_row.expires_at,
    'api_key',v_key
  ));
end;
$$;

create or replace function api.list_api_keys(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,integration
as $$
declare v_data jsonb;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'integration.read') then
    raise exception 'permission_denied:integration.read' using errcode='42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'name',name,'key_prefix',key_prefix,'scopes',scopes,'rate_limit_per_minute',rate_limit_per_minute,
    'status',status,'last_used_at',last_used_at,'expires_at',expires_at,'created_at',created_at,'revoked_at',revoked_at
  ) order by created_at desc),'[]'::jsonb) into v_data
  from integration.api_credentials where organization_id=p_organization_id;
  return jsonb_build_object('data',v_data);
end;
$$;

create or replace function api.revoke_api_key(p_organization_id uuid,p_credential_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,integration,audit
as $$
declare v_before integration.api_credentials%rowtype; v_after integration.api_credentials%rowtype;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'integration.manage') then
    raise exception 'permission_denied:integration.manage' using errcode='42501';
  end if;
  select * into v_before from integration.api_credentials where organization_id=p_organization_id and id=p_credential_id for update;
  if not found then raise exception 'api_credential_not_found' using errcode='P0002'; end if;
  update integration.api_credentials set status='revoked',revoked_at=now() where id=p_credential_id returning * into v_after;
  perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'api_key.revoked','api_credential',p_credential_id,to_jsonb(v_before),to_jsonb(v_after));
  return jsonb_build_object('revoked',true);
end;
$$;

create or replace function api.create_transport_order_command(
  p_organization_id uuid,p_payload jsonb,p_idempotency_key text,p_payload_hash text,
  p_actor_user_id uuid,p_api_credential_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,integration,audit
as $$
declare v_result jsonb; v_resource_id uuid;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.create','transport.create');
  v_result:=app.create_transport_order(p_organization_id,p_payload,p_idempotency_key,p_payload_hash,p_request_id,p_correlation_id);
  v_resource_id:=(v_result#>>'{data,id}')::uuid;
  if v_resource_id is not null then
    update app.transport_orders set created_by=coalesce(p_actor_user_id,created_by) where id=v_resource_id and organization_id=p_organization_id;
    perform audit.write_log_as(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.created.api','transport_order',v_resource_id,null,v_result,'{}'::jsonb,p_request_id,p_correlation_id);
  end if;
  return v_result;
end;
$$;

create or replace function api.cancel_transport_order_command(
  p_organization_id uuid,p_transport_order_id uuid,p_expected_version bigint,p_reason_code text,
  p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,app,integration,audit
as $$
declare v_existing integration.idempotency_records%rowtype; v_transport app.transport_orders%rowtype; v_response jsonb; v_hash text;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.cancel','transport.cancel');
  if p_idempotency_key is null or length(p_idempotency_key)<8 then raise exception 'idempotency_key_required' using errcode='22023'; end if;
  v_hash:=encode(digest(p_transport_order_id::text||':'||p_expected_version::text||':'||coalesce(p_reason_code,''),'sha256'),'hex');
  select * into v_existing from integration.idempotency_records where organization_id=p_organization_id and scope='transport.cancel:'||p_transport_order_id::text and idempotency_key=p_idempotency_key for update;
  if found then
    if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
    if v_existing.completed_at is not null then return v_existing.response_body; end if;
  else
    insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until)
    values(p_organization_id,'transport.cancel:'||p_transport_order_id::text,p_idempotency_key,v_hash,now()+interval '60 seconds');
  end if;
  select * into v_transport from app.transport_orders where organization_id=p_organization_id and id=p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;
  if v_transport.status_version<>p_expected_version then
    v_response:=jsonb_build_object('cancelled',false,'reason','version_conflict','current_version',v_transport.status_version);
  elsif v_transport.status in ('completed','cancelled','failed','returned') then
    v_response:=jsonb_build_object('cancelled',false,'reason','terminal_status','current_status',v_transport.status);
  else
    update app.transport_orders set status='cancelled',status_version=status_version+1,cancelled_at=now() where id=p_transport_order_id returning * into v_transport;
    update dispatch.assignments set status='cancelled',completed_at=now() where organization_id=p_organization_id and transport_order_id=p_transport_order_id and status='active';
    update dispatch.dispatch_offers set status='withdrawn',version=version+1 where organization_id=p_organization_id and transport_order_id=p_transport_order_id and status='active';
    insert into app.transport_status_events(organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,reason_code,request_id,correlation_id)
    values(p_organization_id,p_transport_order_id,null,'cancelled',v_transport.status_version,p_actor_user_id,case when p_api_credential_id is null then 'user' else 'integration' end,'api',p_reason_code,p_request_id,p_correlation_id);
    perform integration.append_domain_event(p_organization_id,'transport.cancelled','transport_order',p_transport_order_id,jsonb_build_object('reason_code',p_reason_code),p_request_id,p_correlation_id);
    perform audit.write_log_as(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.cancelled','transport_order',p_transport_order_id,null,to_jsonb(v_transport),jsonb_build_object('reason_code',p_reason_code),p_request_id,p_correlation_id);
    v_response:=jsonb_build_object('cancelled',true,'status','cancelled','status_version',v_transport.status_version);
  end if;
  update integration.idempotency_records set response_status=200,response_body=v_response,resource_id=p_transport_order_id,completed_at=now(),locked_until=null
  where organization_id=p_organization_id and scope='transport.cancel:'||p_transport_order_id::text and idempotency_key=p_idempotency_key;
  return v_response;
end;
$$;

create or replace function api.start_dispatch_command(
  p_organization_id uuid,p_transport_order_id uuid,p_policy_version_id uuid,p_expected_version bigint,
  p_idempotency_key text,p_actor_user_id uuid,p_api_credential_id uuid,p_request_id text,p_correlation_id text
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,api,dispatch
as $$
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'dispatch.manage','dispatch.manage');
  return dispatch.start_dispatch_engine(p_organization_id,p_transport_order_id,p_policy_version_id,p_expected_version,p_idempotency_key,p_actor_user_id,p_request_id,p_correlation_id);
end;
$$;

create or replace function api.accept_offer_command(
  p_organization_id uuid,p_offer_id uuid,p_expected_version bigint,p_device_request_id text,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,dispatch
as $$
begin
  return dispatch.accept_offer_hardened(p_organization_id,p_offer_id,p_expected_version,p_device_request_id,p_actor_user_id);
end;
$$;

create or replace function api.reject_offer_command(
  p_organization_id uuid,p_offer_id uuid,p_reason_code text,p_device_request_id text,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,dispatch
as $$
begin
  return dispatch.reject_offer_hardened(p_organization_id,p_offer_id,p_reason_code,p_device_request_id,p_actor_user_id);
end;
$$;

create or replace function api.submit_assignment_event_command(
  p_organization_id uuid,p_assignment_id uuid,p_client_event_id text,p_event_type text,p_to_status text,
  p_sequence_number bigint,p_occurred_at_device timestamptz,p_expected_transport_version integer,p_payload jsonb,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,dispatch
as $$
begin
  return dispatch.submit_assignment_event_hardened(p_organization_id,p_assignment_id,p_client_event_id,p_event_type,p_to_status,p_sequence_number,p_occurred_at_device,p_expected_transport_version,p_payload,p_actor_user_id);
end;
$$;

create or replace function api.list_customers(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid,p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,api,app
as $$
declare v_data jsonb;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'transport.read','transport.read');
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'external_reference',external_reference,'legal_name',legal_name,'status',status) order by legal_name),'[]'::jsonb)
  into v_data from (select * from app.customers where organization_id=p_organization_id order by legal_name limit greatest(1,least(p_limit,200))) c;
  return jsonb_build_object('data',v_data);
end;
$$;

create or replace function api.set_driver_availability(
  p_organization_id uuid,p_status text,p_available_until timestamptz,p_actor_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,app,fleet,audit
as $$
declare v_driver fleet.drivers%rowtype; v_availability fleet.driver_availability%rowtype;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  if p_status not in ('available','busy','offline','break') then raise exception 'invalid_availability_status' using errcode='22023'; end if;
  insert into fleet.driver_availability(organization_id,driver_id,available_from,available_until,status,updated_at)
  values(p_organization_id,v_driver.id,now(),p_available_until,p_status,now())
  on conflict(organization_id,driver_id) do update set available_from=now(),available_until=excluded.available_until,status=excluded.status,updated_at=now()
  returning * into v_availability;
  perform audit.write_log_as(p_organization_id,p_actor_user_id,null,'driver.availability_changed','driver',v_driver.id,null,to_jsonb(v_availability));
  return jsonb_build_object('data',to_jsonb(v_availability));
end;
$$;

create or replace function api.start_driver_shift(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,fleet,app,audit
as $$
declare v_driver fleet.drivers%rowtype; v_shift fleet.driver_shifts%rowtype;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  select * into v_shift from fleet.driver_shifts where organization_id=p_organization_id and driver_id=v_driver.id and status='active' for update;
  if not found then
    insert into fleet.driver_shifts(organization_id,driver_id,started_at,status) values(p_organization_id,v_driver.id,now(),'active') returning * into v_shift;
  end if;
  perform api.set_driver_availability(p_organization_id,'available',null,p_actor_user_id);
  return jsonb_build_object('data',to_jsonb(v_shift));
end;
$$;

create or replace function api.end_driver_shift(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,fleet,app
as $$
declare v_driver fleet.drivers%rowtype; v_shift fleet.driver_shifts%rowtype;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  update fleet.driver_shifts set status='completed',ended_at=now() where organization_id=p_organization_id and driver_id=v_driver.id and status='active' returning * into v_shift;
  perform api.set_driver_availability(p_organization_id,'offline',null,p_actor_user_id);
  return jsonb_build_object('data',case when v_shift.id is null then null else to_jsonb(v_shift) end);
end;
$$;

create or replace function api.production_readiness(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,configuration,fleet,integration
as $$
declare v_blockers jsonb:='[]'::jsonb;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'organization.manage') then raise exception 'permission_denied:organization.manage' using errcode='42501'; end if;
  if not exists(select 1 from app.organization_members where organization_id=p_organization_id and status='active') then v_blockers:=v_blockers||jsonb_build_array('no_active_members'); end if;
  if not exists(select 1 from app.customers where organization_id=p_organization_id and status='active') then v_blockers:=v_blockers||jsonb_build_array('no_active_customer'); end if;
  if not exists(select 1 from fleet.drivers where organization_id=p_organization_id and status='active') then v_blockers:=v_blockers||jsonb_build_array('no_active_driver'); end if;
  if not exists(select 1 from fleet.vehicles where organization_id=p_organization_id and status='active') then v_blockers:=v_blockers||jsonb_build_array('no_active_vehicle'); end if;
  if not exists(select 1 from configuration.workflow_versions where organization_id=p_organization_id and state='published') then v_blockers:=v_blockers||jsonb_build_array('no_published_workflow'); end if;
  if not exists(select 1 from configuration.dispatch_policy_versions where organization_id=p_organization_id and state='published') then v_blockers:=v_blockers||jsonb_build_array('no_published_dispatch_policy'); end if;
  if exists(select 1 from integration.worker_heartbeats where last_seen_at<now()-interval '10 minutes') then v_blockers:=v_blockers||jsonb_build_array('worker_heartbeat_stale'); end if;
  return jsonb_build_object('ready',jsonb_array_length(v_blockers)=0,'blockers',v_blockers,'checked_at',now());
end;
$$;


create or replace function api.get_driver_home(p_organization_id uuid,p_actor_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,app,fleet,dispatch
as $$
declare v_driver fleet.drivers%rowtype; v_availability fleet.driver_availability%rowtype; v_assignment jsonb; v_offer_count bigint;
begin
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  select * into v_availability from fleet.driver_availability where organization_id=p_organization_id and driver_id=v_driver.id;
  select jsonb_build_object(
    'id',a.id,'transport_order_id',a.transport_order_id,'status',a.status,'accepted_at',a.accepted_at,
    'transport',jsonb_build_object('id',t.id,'order_number',t.order_number,'transport_type',t.transport_type,'service_level',t.service_level,'status',t.status,'status_version',t.status_version),
    'stops',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'sequence',s.sequence_number,'type',s.stop_type,'status',s.status,'instructions',s.instructions,'location',jsonb_build_object('name',l.name,'address_line_1',l.address_line_1,'postal_code',l.postal_code,'city',l.city,'country_code',l.country_code,'timezone',l.timezone)) order by s.sequence_number),'[]'::jsonb) from app.stops s join app.locations l on l.id=s.location_id where s.transport_order_id=t.id)
  ) into v_assignment
  from dispatch.assignments a join app.transport_orders t on t.id=a.transport_order_id and t.organization_id=a.organization_id
  where a.organization_id=p_organization_id and a.driver_id=v_driver.id and a.status='active' order by a.accepted_at desc limit 1;
  select count(*) into v_offer_count from dispatch.offer_recipients r join dispatch.dispatch_offers o on o.id=r.offer_id and o.organization_id=r.organization_id
  where r.organization_id=p_organization_id and r.driver_id=v_driver.id and r.status in ('queued','sent','viewed') and o.status='active' and o.expires_at>now();
  return jsonb_build_object('driver',jsonb_build_object('id',v_driver.id,'display_name',v_driver.display_name,'preferred_locale',v_driver.preferred_locale),
    'availability',case when v_availability.id is null then null else to_jsonb(v_availability) end,'active_assignment',v_assignment,'pending_offer_count',v_offer_count);
end;
$$;


create or replace function api.get_document_download_target(
  p_organization_id uuid,p_document_id uuid,p_actor_user_id uuid,p_api_credential_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,api,app,fleet,dispatch,documents
as $$
declare v_document documents.document_records%rowtype; v_version documents.document_versions%rowtype; v_driver_user_id uuid;
begin
  select * into v_document from documents.document_records where organization_id=p_organization_id and id=p_document_id;
  if not found then raise exception 'document_not_found' using errcode='P0002'; end if;
  if v_document.assignment_id is not null and p_actor_user_id is not null then
    select d.user_id into v_driver_user_id from dispatch.assignments a join fleet.drivers d on d.id=a.driver_id and d.organization_id=a.organization_id
    where a.organization_id=p_organization_id and a.id=v_document.assignment_id;
  end if;
  if p_actor_user_id is distinct from v_driver_user_id then
    perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'documents.read','documents.read');
  end if;
  select * into v_version from documents.document_versions where organization_id=p_organization_id and document_id=p_document_id and version=v_document.current_version and scan_status='clean';
  if not found then raise exception 'document_not_available' using errcode='42501'; end if;
  return jsonb_build_object('bucket',v_version.bucket,'object_path',v_version.object_path,'filename',v_version.original_filename,'mime_type',v_version.mime_type,'size_bytes',v_version.size_bytes,'checksum_sha256',v_version.checksum_sha256);
end;
$$;

-- Prevent direct API or client mutation paths and expose only vetted facade functions.
revoke execute on all functions in schema api from public,anon,authenticated;
revoke execute on function audit.write_log_as(uuid,uuid,uuid,text,text,uuid,jsonb,jsonb,jsonb,text,text) from public,anon,authenticated;
grant execute on all functions in schema api to service_role;
grant execute on function audit.write_log_as(uuid,uuid,uuid,text,text,uuid,jsonb,jsonb,jsonb,text,text) to service_role;

commit;
