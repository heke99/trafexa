begin;

-- PostGIS preflight. Supabase projects may have PostGIS installed in
-- extensions, gis, or public. The functions below include all three trusted
-- locations in their fixed search_path so geography and ST_* resolve safely.
do $$
declare
  v_postgis_schema text;
begin
  select n.nspname
    into v_postgis_schema
  from pg_extension e
  join pg_namespace n on n.oid = e.extnamespace
  where e.extname = 'postgis';

  if v_postgis_schema is null then
    raise exception 'postgis_extension_required: enable PostGIS before this migration'
      using errcode = '42704';
  end if;
end;
$$;


create table if not exists app.user_devices (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references app.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id text not null,
  platform text not null check (platform in ('ios','android','web')),
  push_token text,
  app_version text,
  locale text,
  timezone text,
  status text not null default 'active' check (status in ('active','invalid','revoked','replaced')),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (organization_id,device_id),
  unique (organization_id,push_token)
);
alter table app.notification_deliveries add column if not exists dedupe_key text;
create unique index if not exists notification_deliveries_dedupe_uidx
on app.notification_deliveries(organization_id,dedupe_key) where dedupe_key is not null;

create or replace function app.enqueue_offer_notifications(p_offer_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, app, fleet, dispatch
as $$
declare v_recipient record; v_delivery_id uuid; v_count integer:=0;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  for v_recipient in
    select o.organization_id,o.id offer_id,o.expires_at,t.order_number,t.transport_type,
      r.driver_id,d.user_id,d.phone,d.preferred_locale,ud.push_token,
      coalesce(ud.locale,d.preferred_locale,org.default_locale,'sv-SE') locale
    from dispatch.dispatch_offers o
    join dispatch.offer_recipients r on r.offer_id=o.id and r.organization_id=o.organization_id
    join fleet.drivers d on d.id=r.driver_id and d.organization_id=r.organization_id
    join app.organizations org on org.id=o.organization_id
    left join lateral (
      select x.* from app.user_devices x where x.organization_id=o.organization_id and x.user_id=d.user_id and x.status='active' and x.push_token is not null order by x.last_seen_at desc limit 1
    ) ud on true
    join app.transport_orders t on t.id=o.transport_order_id and t.organization_id=o.organization_id
    where o.id=p_offer_id and r.status in ('queued','sent') and d.user_id is not null
  loop
    if v_recipient.push_token is not null then
      insert into app.notification_deliveries(organization_id,user_id,recipient_address,event_type,channel,locale,status,payload,dedupe_key)
      values(v_recipient.organization_id,v_recipient.user_id,v_recipient.push_token,'offer.created','push',v_recipient.locale,'pending',
        jsonb_build_object('offer_id',v_recipient.offer_id,'order_number',v_recipient.order_number,'transport_type',v_recipient.transport_type,'expires_at',v_recipient.expires_at),
        'offer:'||v_recipient.offer_id::text||':push:'||v_recipient.user_id::text)
      on conflict (organization_id,dedupe_key) where dedupe_key is not null do nothing returning id into v_delivery_id;
      if v_delivery_id is not null then perform pgmq.send('push_notifications',jsonb_build_object('delivery_id',v_delivery_id)); v_count:=v_count+1; end if;
    elsif v_recipient.phone is not null then
      insert into app.notification_deliveries(organization_id,user_id,recipient_address,event_type,channel,locale,status,payload,dedupe_key)
      values(v_recipient.organization_id,v_recipient.user_id,v_recipient.phone,'offer.created','sms',v_recipient.locale,'pending',
        jsonb_build_object('offer_id',v_recipient.offer_id,'order_number',v_recipient.order_number,'expires_at',v_recipient.expires_at),
        'offer:'||v_recipient.offer_id::text||':sms:'||v_recipient.user_id::text)
      on conflict (organization_id,dedupe_key) where dedupe_key is not null do nothing returning id into v_delivery_id;
      if v_delivery_id is not null then perform pgmq.send('sms_notifications',jsonb_build_object('delivery_id',v_delivery_id)); v_count:=v_count+1; end if;
    end if;
  end loop;
  return v_count;
end;
$$;

create or replace function api.register_device(
  p_organization_id uuid,p_actor_user_id uuid,p_device_id text,p_platform text,p_push_token text,p_app_version text,p_locale text,p_timezone text
)
returns jsonb
language plpgsql security definer
set search_path=pg_catalog,app,tracking,fleet
as $$
declare v_driver fleet.drivers%rowtype; v_device tracking.device_registrations%rowtype;
begin
  if not app.user_has_permission(p_actor_user_id,p_organization_id,'fleet.read') then
    select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
    if not found then raise exception 'driver_profile_required' using errcode='42501'; end if;
  else
    select * into v_driver from fleet.drivers where organization_id=p_organization_id and user_id=p_actor_user_id and status='active';
  end if;
  if v_driver.id is null then raise exception 'driver_profile_required' using errcode='42501'; end if;
  insert into tracking.device_registrations(organization_id,driver_id,device_id,platform,app_version,status,last_seen_at)
  values(p_organization_id,v_driver.id,p_device_id,p_platform,p_app_version,'active',now())
  on conflict (organization_id,device_id) do update set driver_id=excluded.driver_id,platform=excluded.platform,app_version=excluded.app_version,status='active',last_seen_at=now(),revoked_at=null
  returning * into v_device;
  insert into app.user_devices(organization_id,user_id,device_id,platform,push_token,app_version,locale,timezone,status,last_seen_at)
  values(p_organization_id,p_actor_user_id,p_device_id,p_platform,nullif(p_push_token,''),p_app_version,p_locale,p_timezone,'active',now())
  on conflict (organization_id,device_id) do update set push_token=excluded.push_token,app_version=excluded.app_version,locale=excluded.locale,timezone=excluded.timezone,status='active',last_seen_at=now();
  return jsonb_build_object('device_registration_id',v_device.id,'driver_id',v_driver.id,'status',v_device.status);
end;
$$;

create or replace function api.start_tracking_session(
  p_organization_id uuid,p_assignment_id uuid,p_device_id text,p_actor_user_id uuid
)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,app,fleet,dispatch,tracking
as $$
declare v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_device tracking.device_registrations%rowtype; v_session tracking.tracking_sessions%rowtype;
begin
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id and status='active' for update;
  if not found then raise exception 'active_assignment_required' using errcode='42501'; end if;
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'assignment_not_owned_by_driver' using errcode='42501'; end if;
  select * into v_device from tracking.device_registrations where organization_id=p_organization_id and driver_id=v_driver.id and device_id=p_device_id and status='active';
  if not found then raise exception 'registered_device_required' using errcode='42501'; end if;
  update tracking.tracking_sessions set status='expired',ended_at=now() where assignment_id=p_assignment_id and device_registration_id=v_device.id and status='active' and expires_at<=now();
  select * into v_session from tracking.tracking_sessions where assignment_id=p_assignment_id and device_registration_id=v_device.id and status='active' for update;
  if not found then
    insert into tracking.tracking_sessions(organization_id,assignment_id,driver_id,device_registration_id,expires_at)
    values(p_organization_id,p_assignment_id,v_driver.id,v_device.id,least(now()+interval '16 hours',coalesce(v_assignment.completed_at,now()+interval '16 hours')))
    returning * into v_session;
  end if;
  return jsonb_build_object('tracking_session_id',v_session.id,'expires_at',v_session.expires_at,'last_sequence_number',v_session.last_sequence_number);
end;
$$;

create or replace function api.ingest_driver_position(
  p_organization_id uuid,p_tracking_session_id uuid,p_sequence_number bigint,p_longitude double precision,p_latitude double precision,
  p_heading smallint,p_speed_kmh numeric,p_accuracy_m numeric,p_occurred_at timestamptz,p_actor_user_id uuid,p_metadata jsonb default '{}'::jsonb
)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,app,fleet,dispatch,tracking,extensions,gis,public
as $$
declare v_session tracking.tracking_sessions%rowtype; v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_position geography(point,4326); v_seconds numeric; v_distance numeric; v_implied_speed numeric:=0; v_spoof boolean:=false; v_id bigint;
begin
  select * into v_session from tracking.tracking_sessions where organization_id=p_organization_id and id=p_tracking_session_id for update;
  if not found or v_session.status<>'active' or v_session.expires_at<=now() then raise exception 'tracking_session_not_active' using errcode='42501'; end if;
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=v_session.assignment_id and status='active';
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_session.driver_id and user_id=p_actor_user_id and status='active';
  if v_assignment.id is null or v_driver.id is null then raise exception 'tracking_principal_invalid' using errcode='42501'; end if;
  if p_sequence_number<=v_session.last_sequence_number then return jsonb_build_object('accepted',false,'reason','sequence_out_of_order','latest_sequence',v_session.last_sequence_number); end if;
  if p_occurred_at>now()+interval '2 minutes' or p_occurred_at<now()-interval '24 hours' then return jsonb_build_object('accepted',false,'reason','device_timestamp_invalid'); end if;
  if p_longitude not between -180 and 180 or p_latitude not between -90 and 90 then raise exception 'invalid_coordinates' using errcode='22023'; end if;
  v_position:=st_setsrid(st_makepoint(p_longitude,p_latitude),4326)::geography;
  if v_session.last_position is not null and v_session.last_position_at is not null and p_occurred_at>v_session.last_position_at then
    v_seconds:=extract(epoch from p_occurred_at-v_session.last_position_at);
    v_distance:=st_distance(v_session.last_position,v_position);
    v_implied_speed:=(v_distance/v_seconds)*3.6;
  end if;
  v_spoof:=coalesce(p_accuracy_m,0)>200 or coalesce(p_speed_kmh,0)>180 or v_implied_speed>200;
  insert into tracking.driver_positions(organization_id,driver_id,assignment_id,tracking_session_id,sequence_number,position,heading,speed_kmh,accuracy_m,source,device_id,occurred_at,is_suspected_spoofing,metadata)
  select p_organization_id,v_driver.id,v_assignment.id,v_session.id,p_sequence_number,v_position,p_heading,p_speed_kmh,p_accuracy_m,'mobile',d.device_id,p_occurred_at,v_spoof,
    coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('implied_speed_kmh',round(v_implied_speed,2))
  from tracking.device_registrations d where d.id=v_session.device_registration_id
  returning id into v_id;
  update tracking.tracking_sessions set last_sequence_number=p_sequence_number,last_position=v_position,last_position_at=p_occurred_at where id=v_session.id;
  update tracking.device_registrations set last_seen_at=now() where id=v_session.device_registration_id;
  return jsonb_build_object('accepted',true,'position_id',v_id,'suspected_spoofing',v_spoof,'implied_speed_kmh',round(v_implied_speed,2));
end;
$$;

create or replace function dispatch.submit_assignment_event_hardened(
  p_organization_id uuid,p_assignment_id uuid,p_event_type text,p_client_event_id text,p_device_id text,p_sequence_number bigint,
  p_occurred_at_device timestamptz,p_payload_version integer,p_payload jsonb,p_actor_user_id uuid
)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,app,fleet,dispatch,tracking,documents,integration,audit
as $$
declare v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_transport app.transport_orders%rowtype; v_existing tracking.tracking_events%rowtype; v_to_status app.transport_status; v_next_version bigint; v_event_id uuid; v_reason text;
begin
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id for update;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id and status='active';
  if not found then raise exception 'assignment_not_owned_by_driver' using errcode='42501'; end if;
  if not exists(select 1 from tracking.device_registrations d where d.organization_id=p_organization_id and d.driver_id=v_driver.id and d.device_id=p_device_id and d.status='active') then raise exception 'registered_device_required' using errcode='42501'; end if;
  select * into v_existing from tracking.tracking_events where organization_id=p_organization_id and device_id=p_device_id and client_event_id=p_client_event_id;
  if found then return jsonb_build_object('accepted',v_existing.sync_status in ('accepted','duplicate'),'duplicate',true,'reason',v_existing.payload->>'rejection_reason','tracking_event_id',v_existing.id); end if;
  if v_assignment.status<>'active' then v_reason:='assignment_not_active'; end if;
  if p_sequence_number<=coalesce((select max(sequence_number) from tracking.tracking_events where assignment_id=p_assignment_id and device_id=p_device_id and sync_status in ('accepted','duplicate')),0) then v_reason:='sequence_out_of_order'; end if;
  v_to_status:=case p_event_type
    when 'en_route_to_pickup' then 'en_route_to_pickup'::app.transport_status when 'arrived_at_pickup' then 'arrived_at_pickup'::app.transport_status
    when 'loading' then 'loading'::app.transport_status when 'loaded' then 'loaded'::app.transport_status when 'en_route_to_delivery' then 'en_route_to_delivery'::app.transport_status
    when 'arrived_at_delivery' then 'arrived_at_delivery'::app.transport_status when 'unloading' then 'unloading'::app.transport_status when 'delivered' then 'delivered'::app.transport_status
    when 'proof_of_delivery_submitted' then 'proof_of_delivery_submitted'::app.transport_status when 'delivery_failed' then 'delivery_failed'::app.transport_status
    when 'returned' then 'returned'::app.transport_status when 'partially_completed' then 'partially_completed'::app.transport_status else null end;
  if v_to_status is null then v_reason:='unsupported_event_type'; end if;
  select * into v_transport from app.transport_orders where organization_id=p_organization_id and id=v_assignment.transport_order_id for update;
  if v_reason is null and not exists(select 1 from app.allowed_transport_transitions where from_status=v_transport.status and to_status=v_to_status) then v_reason:='invalid_status_transition'; end if;
  if v_reason is null and v_to_status='proof_of_delivery_submitted' and not exists(select 1 from documents.proof_of_delivery where assignment_id=p_assignment_id) then v_reason:='proof_of_delivery_required'; end if;
  insert into tracking.tracking_events(organization_id,transport_order_id,assignment_id,event_type,client_event_id,device_id,sequence_number,occurred_at_device,payload_version,sync_status,payload)
  values(p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_event_type,p_client_event_id,p_device_id,p_sequence_number,p_occurred_at_device,p_payload_version,case when v_reason is null then 'accepted' else 'rejected' end,coalesce(p_payload,'{}'::jsonb)||case when v_reason is null then '{}'::jsonb else jsonb_build_object('rejection_reason',v_reason) end)
  returning id into v_event_id;
  if v_reason is not null then return jsonb_build_object('accepted',false,'reason',v_reason,'tracking_event_id',v_event_id,'current_status',v_transport.status); end if;
  v_next_version:=v_transport.status_version+1;
  update app.transport_orders set status=v_to_status,status_version=v_next_version where id=v_transport.id;
  insert into app.transport_status_events(organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload,occurred_at,received_at)
  values(p_organization_id,v_transport.id,v_transport.status,v_to_status,v_next_version,p_actor_user_id,'driver','mobile_offline_sync',jsonb_build_object('assignment_id',p_assignment_id,'tracking_event_id',v_event_id,'client_event_id',p_client_event_id),p_occurred_at_device,now());
  perform integration.append_domain_event(p_organization_id,'transport.status_changed','transport_order',v_transport.id,jsonb_build_object('from',v_transport.status,'to',v_to_status,'version',v_next_version,'assignment_id',p_assignment_id,'client_event_id',p_client_event_id));
  perform audit.write_log(p_organization_id,'transport.status_changed','transport_order',v_transport.id,jsonb_build_object('status',v_transport.status,'version',v_transport.status_version),jsonb_build_object('status',v_to_status,'version',v_next_version),jsonb_build_object('source','mobile_offline_sync','assignment_id',p_assignment_id,'client_event_id',p_client_event_id),null,null,'driver');
  return jsonb_build_object('accepted',true,'duplicate',false,'tracking_event_id',v_event_id,'status',v_to_status,'status_version',v_next_version);
end;
$$;

create or replace function api.create_incident(p_organization_id uuid,p_assignment_id uuid,p_payload jsonb,p_actor_user_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,fleet,dispatch,documents,integration as $$
declare v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_incident documents.incidents%rowtype; v_existing integration.idempotency_records%rowtype; v_hash text:=encode(digest(p_payload::text,'sha256'),'hex');
begin
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id;
  if not found and not app.user_has_permission(p_actor_user_id,p_organization_id,'transport.update') then raise exception 'permission_denied:incident.create' using errcode='42501'; end if;
  select * into v_existing from integration.idempotency_records where organization_id=p_organization_id and scope='incident.create:'||p_assignment_id::text and idempotency_key=p_idempotency_key for update;
  if found and v_existing.completed_at is not null then return v_existing.response_body; end if;
  if not found then insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until) values(p_organization_id,'incident.create:'||p_assignment_id::text,p_idempotency_key,v_hash,now()+interval '60 seconds');
  elsif v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if;
  insert into documents.incidents(organization_id,transport_order_id,assignment_id,incident_type,severity,description,description_locale,occurred_at,reported_by)
  values(p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_payload->>'incidentType',p_payload->>'severity',p_payload->>'description',p_payload->>'locale',coalesce((p_payload->>'occurredAt')::timestamptz,now()),p_actor_user_id)
  returning * into v_incident;
  perform integration.append_domain_event(p_organization_id,'incident.created','incident',v_incident.id,jsonb_build_object('transport_order_id',v_assignment.transport_order_id,'assignment_id',p_assignment_id,'severity',v_incident.severity));
  update integration.idempotency_records set response_status=201,response_body=jsonb_build_object('data',to_jsonb(v_incident)),resource_id=v_incident.id,completed_at=now(),locked_until=null where organization_id=p_organization_id and scope='incident.create:'||p_assignment_id::text and idempotency_key=p_idempotency_key;
  return jsonb_build_object('data',to_jsonb(v_incident));
end; $$;

create or replace function api.prepare_document_upload(p_organization_id uuid,p_assignment_id uuid,p_document_type text,p_filename text,p_mime_type text,p_size_bytes bigint,p_checksum_sha256 text,p_actor_user_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,fleet,dispatch,documents,integration as $$
declare v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_document documents.document_records%rowtype; v_version documents.document_versions%rowtype; v_path text; v_existing integration.idempotency_records%rowtype; v_hash text;
begin
  if p_size_bytes<=0 or p_size_bytes>52428800 then raise exception 'file_size_invalid' using errcode='22023'; end if;
  if p_checksum_sha256 !~ '^[0-9a-f]{64}$' then raise exception 'checksum_invalid' using errcode='22023'; end if;
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id;
  if not found then raise exception 'assignment_not_found' using errcode='P0002'; end if;
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id;
  if not found and not app.user_has_permission(p_actor_user_id,p_organization_id,'documents.manage') then raise exception 'permission_denied:documents.manage' using errcode='42501'; end if;
  v_hash:=encode(digest(p_assignment_id::text||p_document_type||p_filename||p_checksum_sha256,'sha256'),'hex');
  select * into v_existing from integration.idempotency_records where organization_id=p_organization_id and scope='document.prepare:'||p_assignment_id::text and idempotency_key=p_idempotency_key for update;
  if found then if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if; if v_existing.completed_at is not null then return v_existing.response_body; end if; end if;
  if not found then insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until) values(p_organization_id,'document.prepare:'||p_assignment_id::text,p_idempotency_key,v_hash,now()+interval '60 seconds'); end if;
  insert into documents.document_records(organization_id,transport_order_id,assignment_id,document_type,current_version,created_by)
  values(p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_document_type,1,p_actor_user_id) returning * into v_document;
  v_path:=p_organization_id::text||'/'||v_assignment.transport_order_id::text||'/'||v_document.id::text||'/1/'||regexp_replace(p_filename,'[^A-Za-z0-9._-]','_','g');
  insert into documents.document_versions(organization_id,document_id,version,bucket,object_path,original_filename,mime_type,size_bytes,checksum_sha256,scan_status,uploaded_by)
  values(p_organization_id,v_document.id,1,case when p_document_type='proof_of_delivery' then 'proof-of-delivery' when p_document_type='incident_photo' then 'incident-photos' else 'transport-documents' end,v_path,p_filename,p_mime_type,p_size_bytes,p_checksum_sha256,'quarantined',p_actor_user_id)
  returning * into v_version;
  update integration.idempotency_records set response_status=201,response_body=jsonb_build_object('document_id',v_document.id,'document_version_id',v_version.id,'bucket',v_version.bucket,'object_path',v_path),resource_id=v_document.id,completed_at=now(),locked_until=null where organization_id=p_organization_id and scope='document.prepare:'||p_assignment_id::text and idempotency_key=p_idempotency_key;
  return jsonb_build_object('document_id',v_document.id,'document_version_id',v_version.id,'bucket',v_version.bucket,'object_path',v_path);
end; $$;

create or replace function api.finalize_document_upload(p_organization_id uuid,p_document_version_id uuid,p_actor_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,documents as $$
declare v_version documents.document_versions%rowtype; v_document documents.document_records%rowtype;
begin
  select v.* into v_version from documents.document_versions v where v.organization_id=p_organization_id and v.id=p_document_version_id for update;
  select * into v_document from documents.document_records where organization_id=p_organization_id and id=v_version.document_id;
  if v_version.id is null then raise exception 'document_version_not_found' using errcode='P0002'; end if;
  if v_version.uploaded_by<>p_actor_user_id and not app.user_has_permission(p_actor_user_id,p_organization_id,'documents.manage') then raise exception 'permission_denied:documents.manage' using errcode='42501'; end if;
  if v_version.scan_status not in ('quarantined','failed') then return jsonb_build_object('queued',false,'status',v_version.scan_status); end if;
  update documents.document_versions set scan_status='pending',scan_error_code=null where id=p_document_version_id;
  perform pgmq.send('document_processing',jsonb_build_object('document_version_id',p_document_version_id));
  return jsonb_build_object('queued',true,'document_version_id',p_document_version_id);
end; $$;

-- Billing links and deterministic V1 price calculation.
alter table billing.charge_lines add column if not exists invoice_basis_id uuid;
alter table billing.charge_lines add column if not exists carrier_settlement_id uuid;
alter table billing.charge_lines
  add constraint charge_lines_invoice_basis_tenant_fk foreign key (organization_id,invoice_basis_id) references billing.customer_invoice_bases(organization_id,id) on delete set null,
  add constraint charge_lines_carrier_settlement_tenant_fk foreign key (organization_id,carrier_settlement_id) references billing.carrier_settlements(organization_id,id) on delete set null;
create unique index if not exists charge_lines_transport_rule_uidx on billing.charge_lines(transport_order_id,flow_type,charge_code,rate_version_id) nulls not distinct;

create or replace function billing.calculate_transport_financials(p_organization_id uuid,p_transport_order_id uuid)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,app,fleet,dispatch,tracking,billing,integration
as $$
declare v_transport app.transport_orders%rowtype; v_assignment dispatch.assignments%rowtype; v_customer_rate billing.rate_versions%rowtype; v_carrier_rate billing.rate_versions%rowtype; v_invoice billing.customer_invoice_bases%rowtype; v_settlement billing.carrier_settlements%rowtype; v_distance_km numeric:=0; v_stops integer:=0; v_base bigint:=0; v_per_km bigint:=0; v_per_stop bigint:=0; v_customer_total bigint:=0; v_carrier_total bigint:=0; v_tax_rate numeric:=0; v_tax bigint:=0;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  select * into v_transport from app.transport_orders where organization_id=p_organization_id and id=p_transport_order_id for update;
  if not found then raise exception 'transport_not_found' using errcode='P0002'; end if;
  if v_transport.status not in ('proof_of_delivery_submitted','completed','returned','partially_completed') then return jsonb_build_object('calculated',false,'reason','transport_not_financially_ready'); end if;
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and transport_order_id=p_transport_order_id order by created_at desc limit 1;
  select coalesce(distance_meters,0)/1000.0 into v_distance_km from tracking.route_snapshots where organization_id=p_organization_id and transport_order_id=p_transport_order_id order by calculated_at desc limit 1;
  select count(*) into v_stops from app.stops where organization_id=p_organization_id and transport_order_id=p_transport_order_id;
  select rv.* into v_customer_rate from billing.rate_agreements ra join billing.rate_versions rv on rv.organization_id=ra.organization_id and rv.rate_agreement_id=ra.id
  where ra.organization_id=p_organization_id and ra.customer_id=v_transport.customer_id and ra.agreement_type='customer' and rv.state='published' and rv.valid_from<=v_transport.created_at and (rv.valid_until is null or rv.valid_until>v_transport.created_at) order by rv.version desc limit 1;
  if v_customer_rate.id is not null then
    v_base:=coalesce((v_customer_rate.rules->>'basePriceMinor')::bigint,0); v_per_km:=coalesce((v_customer_rate.rules->>'perKmMinor')::bigint,0); v_per_stop:=coalesce((v_customer_rate.rules->>'perStopMinor')::bigint,0); v_tax_rate:=coalesce((v_customer_rate.rules->>'taxRate')::numeric,0);
    v_customer_total:=v_base+round(v_distance_km*v_per_km)::bigint+v_stops*v_per_stop;
    insert into billing.customer_invoice_bases(organization_id,customer_id,status,currency_code,total_excluding_tax_minor,tax_minor,total_including_tax_minor,source_period_start,source_period_end)
    values(p_organization_id,v_transport.customer_id,'ready',v_transport.currency_code,v_customer_total,round(v_customer_total*v_tax_rate)::bigint,v_customer_total+round(v_customer_total*v_tax_rate)::bigint,current_date,current_date)
    returning * into v_invoice;
    insert into billing.charge_lines(organization_id,transport_order_id,rate_version_id,invoice_basis_id,flow_type,charge_code,description,quantity,unit_amount_minor,total_amount_minor,currency_code,tax_code,calculation_snapshot)
    values(p_organization_id,p_transport_order_id,v_customer_rate.id,v_invoice.id,'customer_charge','transport_total','Transport price',1,v_customer_total,v_customer_total,v_transport.currency_code,case when v_tax_rate>0 then 'STANDARD' else 'ZERO' end,jsonb_build_object('distance_km',v_distance_km,'stops',v_stops,'rules',v_customer_rate.rules)) on conflict do nothing;
  end if;
  if v_assignment.carrier_id is not null then
    select rv.* into v_carrier_rate from billing.rate_agreements ra join billing.rate_versions rv on rv.organization_id=ra.organization_id and rv.rate_agreement_id=ra.id
    where ra.organization_id=p_organization_id and ra.carrier_id=v_assignment.carrier_id and ra.agreement_type='carrier' and rv.state='published' and rv.valid_from<=v_transport.created_at and (rv.valid_until is null or rv.valid_until>v_transport.created_at) order by rv.version desc limit 1;
    if v_carrier_rate.id is not null then
      v_base:=coalesce((v_carrier_rate.rules->>'basePriceMinor')::bigint,0); v_per_km:=coalesce((v_carrier_rate.rules->>'perKmMinor')::bigint,0); v_per_stop:=coalesce((v_carrier_rate.rules->>'perStopMinor')::bigint,0);
      v_carrier_total:=v_base+round(v_distance_km*v_per_km)::bigint+v_stops*v_per_stop;
      insert into billing.carrier_settlements(organization_id,carrier_id,status,currency_code,total_minor,period_start,period_end)
      values(p_organization_id,v_assignment.carrier_id,'ready',v_transport.currency_code,v_carrier_total,current_date,current_date) returning * into v_settlement;
      insert into billing.charge_lines(organization_id,transport_order_id,rate_version_id,carrier_settlement_id,flow_type,charge_code,description,quantity,unit_amount_minor,total_amount_minor,currency_code,calculation_snapshot)
      values(p_organization_id,p_transport_order_id,v_carrier_rate.id,v_settlement.id,'carrier_compensation','transport_total','Carrier compensation',1,v_carrier_total,v_carrier_total,v_transport.currency_code,jsonb_build_object('distance_km',v_distance_km,'stops',v_stops,'rules',v_carrier_rate.rules)) on conflict do nothing;
    end if;
  end if;
  perform integration.append_domain_event(p_organization_id,'invoice_basis.ready','transport_order',p_transport_order_id,jsonb_build_object('invoice_basis_id',v_invoice.id,'customer_total_minor',v_customer_total));
  if v_settlement.id is not null then perform integration.append_domain_event(p_organization_id,'carrier_settlement.ready','transport_order',p_transport_order_id,jsonb_build_object('carrier_settlement_id',v_settlement.id,'carrier_total_minor',v_carrier_total)); end if;
  return jsonb_build_object('calculated',true,'invoice_basis_id',v_invoice.id,'carrier_settlement_id',v_settlement.id,'customer_total_minor',v_customer_total,'carrier_total_minor',v_carrier_total);
end; $$;

create or replace function api.submit_proof_of_delivery(p_organization_id uuid,p_assignment_id uuid,p_payload jsonb,p_actor_user_id uuid,p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,fleet,dispatch,documents,integration,billing,extensions,gis,public as $$
declare v_assignment dispatch.assignments%rowtype; v_driver fleet.drivers%rowtype; v_transport app.transport_orders%rowtype; v_pod documents.proof_of_delivery%rowtype; v_existing integration.idempotency_records%rowtype; v_hash text:=encode(digest(p_payload::text,'sha256'),'hex'); v_next bigint;
begin
  select * into v_assignment from dispatch.assignments where organization_id=p_organization_id and id=p_assignment_id and status='active' for update;
  if not found then raise exception 'active_assignment_required' using errcode='42501'; end if;
  select * into v_driver from fleet.drivers where organization_id=p_organization_id and id=v_assignment.driver_id and user_id=p_actor_user_id;
  if not found and not app.user_has_permission(p_actor_user_id,p_organization_id,'documents.manage') then raise exception 'assignment_not_owned_by_driver' using errcode='42501'; end if;
  if exists(select 1 from jsonb_array_elements_text(coalesce(p_payload->'documentIds','[]'::jsonb)) ids where not exists(select 1 from documents.document_records d join documents.document_versions v on v.document_id=d.id and v.version=d.current_version where d.organization_id=p_organization_id and d.id=ids.value::uuid and d.assignment_id=p_assignment_id and v.scan_status='clean')) then raise exception 'all_pod_documents_must_be_clean' using errcode='22023'; end if;
  select * into v_existing from integration.idempotency_records where organization_id=p_organization_id and scope='pod.submit:'||p_assignment_id::text and idempotency_key=p_idempotency_key for update;
  if found then if v_existing.payload_hash<>v_hash then raise exception 'idempotency_payload_mismatch' using errcode='23505'; end if; if v_existing.completed_at is not null then return v_existing.response_body; end if; else insert into integration.idempotency_records(organization_id,scope,idempotency_key,payload_hash,locked_until) values(p_organization_id,'pod.submit:'||p_assignment_id::text,p_idempotency_key,v_hash,now()+interval '60 seconds'); end if;
  insert into documents.proof_of_delivery(organization_id,transport_order_id,assignment_id,recipient_name,signature_document_id,delivered_at,delivery_position,barcode_value,exception_code,payload,submitted_by)
  values(p_organization_id,v_assignment.transport_order_id,p_assignment_id,p_payload->>'recipientName',nullif(p_payload->>'signatureDocumentId','')::uuid,coalesce((p_payload->>'deliveredAt')::timestamptz,now()),case when p_payload ? 'longitude' and p_payload ? 'latitude' then st_setsrid(st_makepoint((p_payload->>'longitude')::double precision,(p_payload->>'latitude')::double precision),4326)::geography else null end,p_payload->>'barcodeValue',p_payload->>'exceptionCode',p_payload,p_actor_user_id)
  returning * into v_pod;
  select * into v_transport from app.transport_orders where id=v_assignment.transport_order_id for update;
  if v_transport.status in ('delivered','partially_completed') then
    v_next:=v_transport.status_version+1; update app.transport_orders set status='proof_of_delivery_submitted',status_version=v_next where id=v_transport.id;
    insert into app.transport_status_events(organization_id,transport_order_id,from_status,to_status,version,actor_user_id,actor_type,source,payload)
    values(p_organization_id,v_transport.id,v_transport.status,'proof_of_delivery_submitted',v_next,p_actor_user_id,'driver','pod.submit',jsonb_build_object('proof_of_delivery_id',v_pod.id,'assignment_id',p_assignment_id));
  end if;
  perform integration.append_domain_event(p_organization_id,'proof_of_delivery.created','proof_of_delivery',v_pod.id,jsonb_build_object('transport_order_id',v_assignment.transport_order_id,'assignment_id',p_assignment_id));
  perform billing.calculate_transport_financials(p_organization_id,v_assignment.transport_order_id);
  update integration.idempotency_records set response_status=201,response_body=jsonb_build_object('data',to_jsonb(v_pod)),resource_id=v_pod.id,completed_at=now(),locked_until=null where organization_id=p_organization_id and scope='pod.submit:'||p_assignment_id::text and idempotency_key=p_idempotency_key;
  return jsonb_build_object('data',to_jsonb(v_pod));
end; $$;

-- Vault-backed webhook management and PGMQ leases.
create or replace function api.create_webhook_subscription(p_organization_id uuid,p_url text,p_event_types text[],p_secret text,p_timeout_ms integer,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,integration,vault,audit as $$
declare v_secret_id uuid; v_subscription integration.webhook_subscriptions%rowtype;
begin
  perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.manage','integration.manage');
  if p_url !~ '^https://' or p_url ~ '[[:space:]]' then raise exception 'https_webhook_url_required' using errcode='22023'; end if;
  if p_secret is null or length(p_secret)<32 then raise exception 'webhook_secret_too_short' using errcode='22023'; end if;
  v_secret_id:=vault.create_secret(p_secret,'trafexa_webhook_'||gen_random_uuid()::text,'Trafexa webhook signing secret');
  insert into integration.webhook_subscriptions(organization_id,url,event_types,secret_ciphertext,secret_id,timeout_ms,created_by)
  values(p_organization_id,p_url,p_event_types,null,v_secret_id,coalesce(p_timeout_ms,10000),p_actor_user_id) returning * into v_subscription;
  perform audit.write_log(p_organization_id,'webhook.created','webhook_subscription',v_subscription.id,null,jsonb_build_object('url',p_url,'event_types',p_event_types),'{}'::jsonb,null,null,case when p_api_credential_id is null then 'user' else 'integration' end);
  return jsonb_build_object('data',jsonb_build_object('id',v_subscription.id,'url',v_subscription.url,'event_types',v_subscription.event_types,'is_active',v_subscription.is_active,'created_at',v_subscription.created_at));
end; $$;

create or replace function api.list_webhook_subscriptions(p_organization_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,integration as $$
declare v_data jsonb; begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.read','integration.read'); select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'url',s.url,'event_types',s.event_types,'is_active',s.is_active,'timeout_ms',s.timeout_ms,'created_at',s.created_at) order by s.created_at desc),'[]'::jsonb) into v_data from integration.webhook_subscriptions s where s.organization_id=p_organization_id; return jsonb_build_object('data',v_data); end; $$;

create or replace function api.delete_webhook_subscription(p_organization_id uuid,p_subscription_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,integration,vault as $$
declare v_secret_id uuid; begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.manage','integration.manage'); update integration.webhook_subscriptions set is_active=false,updated_at=now() where organization_id=p_organization_id and id=p_subscription_id returning secret_id into v_secret_id; if not found then raise exception 'webhook_subscription_not_found' using errcode='P0002'; end if; return jsonb_build_object('deleted',true); end; $$;

create or replace function integration.materialize_webhook_deliveries(p_limit integer default 500)
returns integer language plpgsql security definer set search_path=pg_catalog,integration as $$
declare v_event record; v_delivery_id uuid; v_count integer:=0;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  for v_event in select * from integration.domain_events where published_at is null order by created_at for update skip locked limit greatest(1,least(p_limit,5000)) loop
    for v_delivery_id in insert into integration.webhook_deliveries(organization_id,subscription_id,domain_event_id)
      select v_event.organization_id,s.id,v_event.id from integration.webhook_subscriptions s where s.organization_id=v_event.organization_id and s.is_active and v_event.event_type=any(s.event_types)
      on conflict do nothing returning id
    loop perform pgmq.send('outbound_webhooks',jsonb_build_object('delivery_id',v_delivery_id)); v_count:=v_count+1; end loop;
    update integration.domain_events set published_at=now() where id=v_event.id;
  end loop;
  return v_count;
end; $$;


-- Webhook secrets must be stored in Supabase Vault. Legacy application ciphertext is not accepted.
update integration.webhook_subscriptions s
set secret_id = vault.create_secret(convert_from(decode(s.secret_ciphertext,'base64'),'utf8'),'trafexa-webhook-'||s.id::text)
where s.secret_id is null and s.secret_ciphertext is not null and s.secret_ciphertext <> '';

alter table integration.webhook_subscriptions alter column secret_id set not null;
alter table integration.webhook_subscriptions alter column secret_ciphertext drop not null;

create or replace function api.claim_webhook_tasks(p_worker_id text,p_limit integer default 25)
returns table(queue_message_id bigint,delivery_id uuid,organization_id uuid,event_id uuid,event_type text,event_version integer,resource_id uuid,request_id text,created_at timestamptz,payload jsonb,target_url text,signing_secret text,timeout_ms integer,attempt_count integer)
language plpgsql security definer set search_path=pg_catalog,integration,vault,pgmq as $$
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  insert into integration.worker_heartbeats(worker_name,worker_id,environment,last_seen_at) values('webhook-worker',p_worker_id,coalesce(current_setting('app.environment',true),'unknown'),now()) on conflict(worker_name,worker_id) do update set last_seen_at=now();
  return query
  with messages as (select * from pgmq.read('outbound_webhooks',90,greatest(1,least(p_limit,100)))), claimed as (
    update integration.webhook_deliveries d set status='processing',worker_id=p_worker_id,lease_expires_at=now()+interval '90 seconds',last_attempt_at=now(),attempt_count=d.attempt_count+1,error_code=null
    from messages m where d.id=(m.message->>'delivery_id')::uuid and d.status in ('pending','retrying','processing') and (d.lease_expires_at is null or d.lease_expires_at<now()) returning d.*,m.msg_id
  )
  select c.msg_id,c.id,c.organization_id,e.id,e.event_type,e.event_version,e.aggregate_id,e.request_id,e.occurred_at,e.payload,s.url,v.decrypted_secret,s.timeout_ms,c.attempt_count
  from claimed c join integration.domain_events e on e.id=c.domain_event_id join integration.webhook_subscriptions s on s.id=c.subscription_id and s.is_active left join vault.decrypted_secrets v on v.id=s.secret_id;
end; $$;

-- Legacy ciphertext fallback is isolated and intentionally returns null after Vault migration.
create or replace function api.complete_webhook_task(p_queue_message_id bigint,p_delivery_id uuid,p_success boolean,p_response_status integer,p_response_headers jsonb,p_response_body_excerpt text,p_error_code text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,integration,pgmq as $$
declare v_status integration.delivery_status; v_delay integer;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  perform integration.complete_webhook_delivery(p_delivery_id,p_success,p_response_status,p_response_headers,p_response_body_excerpt,p_error_code);
  select status,case when next_attempt_at>now() then ceil(extract(epoch from next_attempt_at-now()))::integer else 0 end into v_status,v_delay from integration.webhook_deliveries where id=p_delivery_id;
  perform pgmq.archive('outbound_webhooks',p_queue_message_id);
  if v_status='retrying' then perform pgmq.send('outbound_webhooks',jsonb_build_object('delivery_id',p_delivery_id),greatest(v_delay,1)); end if;
  return jsonb_build_object('status',v_status,'retry_delay_seconds',v_delay);
end; $$;

create or replace function api.replay_webhook_delivery(p_organization_id uuid,p_delivery_id uuid,p_actor_user_id uuid,p_api_credential_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,api,integration as $$
begin perform api.require_principal(p_organization_id,p_actor_user_id,p_api_credential_id,'integration.manage','integration.manage'); update integration.webhook_deliveries set status='pending',attempt_count=0,next_attempt_at=now(),delivered_at=null,error_code=null,worker_id=null,lease_expires_at=null where organization_id=p_organization_id and id=p_delivery_id; if not found then raise exception 'webhook_delivery_not_found' using errcode='P0002'; end if; perform pgmq.send('outbound_webhooks',jsonb_build_object('delivery_id',p_delivery_id)); return jsonb_build_object('replayed',true); end; $$;

create or replace function api.claim_notification_tasks(p_channel text,p_worker_id text,p_limit integer default 50)
returns table(queue_message_id bigint,delivery_id uuid,organization_id uuid,recipient_address text,event_type text,locale text,payload jsonb,attempt_count integer)
language plpgsql security definer set search_path=pg_catalog,app,integration,pgmq as $$
declare v_queue text;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  v_queue:=case p_channel when 'push' then 'push_notifications' when 'sms' then 'sms_notifications' when 'email' then 'email_notifications' else null end;
  if v_queue is null then raise exception 'invalid_notification_channel' using errcode='22023'; end if;
  insert into integration.worker_heartbeats(worker_name,worker_id,environment,last_seen_at) values('notification-worker:'||p_channel,p_worker_id,coalesce(current_setting('app.environment',true),'unknown'),now()) on conflict(worker_name,worker_id) do update set last_seen_at=now();
  return query execute format($q$
    with messages as (select * from pgmq.read(%L,90,%s)), claimed as (
      update app.notification_deliveries d set status='processing',worker_id=%L,lease_expires_at=now()+interval '90 seconds',attempt_count=d.attempt_count+1,error_code=null
      from messages m where d.id=(m.message->>'delivery_id')::uuid and d.channel=%L and d.status in ('pending','retrying','processing') and (d.lease_expires_at is null or d.lease_expires_at<now()) returning d.*,m.msg_id
    ) select msg_id,id,organization_id,recipient_address,event_type,locale,payload,attempt_count from claimed
  $q$,v_queue,greatest(1,least(p_limit,100)),p_worker_id,p_channel);
end; $$;

create or replace function api.complete_notification_task(p_channel text,p_queue_message_id bigint,p_delivery_id uuid,p_success boolean,p_error_code text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,app,pgmq as $$
declare v_queue text; v_attempt integer; v_status integration.delivery_status; v_delay integer;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  v_queue:=case p_channel when 'push' then 'push_notifications' when 'sms' then 'sms_notifications' when 'email' then 'email_notifications' else null end;
  select attempt_count into v_attempt from app.notification_deliveries where id=p_delivery_id for update;
  if p_success then update app.notification_deliveries set status='delivered',delivered_at=now(),worker_id=null,lease_expires_at=null,error_code=null where id=p_delivery_id;
  elsif v_attempt>=8 then update app.notification_deliveries set status='dead_letter',error_code=coalesce(p_error_code,'provider_error'),worker_id=null,lease_expires_at=null where id=p_delivery_id;
  else v_delay:=least(3600,power(2,greatest(v_attempt,1))::integer*10); update app.notification_deliveries set status='retrying',error_code=coalesce(p_error_code,'provider_error'),next_attempt_at=now()+make_interval(secs=>v_delay),worker_id=null,lease_expires_at=null where id=p_delivery_id; end if;
  select status into v_status from app.notification_deliveries where id=p_delivery_id;
  perform pgmq.archive(v_queue,p_queue_message_id);
  if v_status='retrying' then perform pgmq.send(v_queue,jsonb_build_object('delivery_id',p_delivery_id),v_delay); end if;
  return jsonb_build_object('status',v_status,'retry_delay_seconds',coalesce(v_delay,0));
end; $$;

create or replace function api.claim_document_tasks(p_worker_id text,p_limit integer default 25)
returns table(queue_message_id bigint,document_version_id uuid,organization_id uuid,bucket text,object_path text,expected_size_bytes bigint,expected_checksum_sha256 text,expected_mime_type text,attempt_count integer)
language plpgsql security definer set search_path=pg_catalog,documents,integration,pgmq as $$
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  insert into integration.worker_heartbeats(worker_name,worker_id,environment,last_seen_at) values('document-worker',p_worker_id,coalesce(current_setting('app.environment',true),'unknown'),now()) on conflict(worker_name,worker_id) do update set last_seen_at=now();
  return query
  with messages as (select * from pgmq.read('document_processing',180,greatest(1,least(p_limit,100)))), claimed as (
    update documents.document_versions v set worker_id=p_worker_id,lease_expires_at=now()+interval '180 seconds',scan_status='pending'
    from messages m where v.id=(m.message->>'document_version_id')::uuid and v.scan_status in ('pending','failed','quarantined') and (v.lease_expires_at is null or v.lease_expires_at<now()) returning v.*,m.msg_id,m.read_ct
  ) select msg_id,id,organization_id,bucket,object_path,size_bytes,checksum_sha256,mime_type,read_ct from claimed;
end; $$;

create or replace function api.complete_document_task(p_queue_message_id bigint,p_document_version_id uuid,p_clean boolean,p_error_code text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,documents,pgmq as $$
declare v_status documents.scan_status; begin if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if; update documents.document_versions set scan_status=case when p_clean then 'clean'::documents.scan_status when p_error_code='malware_detected' then 'infected'::documents.scan_status else 'failed'::documents.scan_status end,scan_error_code=p_error_code,scanned_at=now(),worker_id=null,lease_expires_at=null where id=p_document_version_id returning scan_status into v_status; perform pgmq.archive('document_processing',p_queue_message_id); return jsonb_build_object('scan_status',v_status); end; $$;

create or replace function api.worker_health()
returns jsonb language plpgsql security definer set search_path=pg_catalog,integration as $$
begin if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if; return jsonb_build_object('workers',(select coalesce(jsonb_agg(to_jsonb(h) order by h.worker_name,h.worker_id),'[]'::jsonb) from integration.worker_heartbeats h),'queue_metrics',(select coalesce(jsonb_agg(to_jsonb(m) order by m.queue_name),'[]'::jsonb) from pgmq.metrics_all() m)); end; $$;

-- All functions are service-only through the HTTP API or protected workers.
revoke execute on all functions in schema api from public,anon,authenticated;
revoke execute on function app.enqueue_offer_notifications(uuid) from public,anon,authenticated;
revoke execute on function dispatch.submit_assignment_event_hardened(uuid,uuid,text,text,text,bigint,timestamptz,integer,jsonb,uuid) from public,anon,authenticated;
revoke execute on function billing.calculate_transport_financials(uuid,uuid) from public,anon,authenticated;
grant execute on all functions in schema api to service_role;
grant execute on function app.enqueue_offer_notifications(uuid) to service_role;
grant execute on function dispatch.submit_assignment_event_hardened(uuid,uuid,text,text,text,bigint,timestamptz,integer,jsonb,uuid) to service_role;
grant execute on function billing.calculate_transport_financials(uuid,uuid) to service_role;
grant execute on function integration.materialize_webhook_deliveries(integer) to service_role;

commit;
