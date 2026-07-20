begin;

create or replace function app.bootstrap_organization(
  p_legal_name text,
  p_trading_name text,
  p_registration_number text,
  p_country_code text default 'SE',
  p_locale text default 'sv-SE',
  p_timezone text default 'Europe/Stockholm',
  p_currency_code text default 'SEK'
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, app, audit
as $$
declare
  v_org app.organizations%rowtype;
  v_member app.organization_members%rowtype;
  v_owner_role_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication_required' using errcode='28000'; end if;
  if length(trim(p_legal_name)) < 2 then raise exception 'legal_name_required' using errcode='22023'; end if;

  insert into app.organizations(legal_name,trading_name,registration_number,country_code,default_locale,timezone,currency_code,status)
  values(trim(p_legal_name),nullif(trim(p_trading_name),''),nullif(trim(p_registration_number),''),upper(p_country_code),p_locale,p_timezone,upper(p_currency_code),'trial')
  returning * into v_org;

  insert into app.organization_members(organization_id,user_id,preferred_locale,status)
  values(v_org.id,auth.uid(),p_locale,'active') returning * into v_member;

  select id into v_owner_role_id from app.roles where organization_id is null and key='tenant_owner';
  insert into app.member_roles(member_id,role_id) values(v_member.id,v_owner_role_id);
  insert into app.subscriptions(organization_id,plan_key,status,current_period_start,current_period_end)
  values(v_org.id,'trial','trialing',now(),now()+interval '30 days');
  insert into app.entitlements(organization_id,key,enabled) values
    (v_org.id,'transport_core',true),(v_org.id,'dispatch',true),(v_org.id,'driver_mobile',true),(v_org.id,'api',true),(v_org.id,'webhooks',true);

  perform audit.write_log(v_org.id,'organization.created','organization',v_org.id,null,to_jsonb(v_org),jsonb_build_object('bootstrap',true));
  return jsonb_build_object('organization_id',v_org.id,'member_id',v_member.id,'status',v_org.status);
end;
$$;

grant execute on function app.bootstrap_organization(text,text,text,text,text,text,text) to authenticated;

create or replace function integration.claim_webhook_deliveries(
  p_worker_id text,
  p_limit integer default 25
)
returns table(
  delivery_id uuid,
  organization_id uuid,
  event_id uuid,
  event_type text,
  event_version integer,
  resource_id uuid,
  request_id text,
  created_at timestamptz,
  payload jsonb,
  target_url text,
  secret_ciphertext text,
  secret_version integer,
  timeout_ms integer,
  attempt_count integer
)
language plpgsql
security definer
set search_path = pg_catalog, integration
as $$
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  return query
  with claimed as (
    select d.id
    from integration.webhook_deliveries d
    where d.status in ('pending','retrying') and d.next_attempt_at<=now()
    order by d.next_attempt_at,d.created_at
    for update skip locked
    limit greatest(1,least(p_limit,100))
  ), updated as (
    update integration.webhook_deliveries d
    set status='processing',last_attempt_at=now(),attempt_count=d.attempt_count+1,
        error_code=null,updated_at=now()
    from claimed c where d.id=c.id
    returning d.*
  )
  select u.id,u.organization_id,e.id,e.event_type,e.event_version,e.aggregate_id,e.request_id,e.occurred_at,e.payload,
         s.url,s.secret_ciphertext,s.secret_version,s.timeout_ms,u.attempt_count
  from updated u
  join integration.domain_events e on e.id=u.domain_event_id
  join integration.webhook_subscriptions s on s.id=u.subscription_id and s.is_active;
end;
$$;

create or replace function integration.complete_webhook_delivery(
  p_delivery_id uuid,
  p_success boolean,
  p_response_status integer default null,
  p_response_headers jsonb default null,
  p_response_body_excerpt text default null,
  p_error_code text default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, integration
as $$
declare v_attempt integer;
begin
  if not app.is_service_role() then raise exception 'service_role_required' using errcode='42501'; end if;
  select attempt_count into v_attempt from integration.webhook_deliveries where id=p_delivery_id for update;
  if not found then raise exception 'delivery_not_found'; end if;
  if p_success then
    update integration.webhook_deliveries set status='delivered',delivered_at=now(),response_status=p_response_status,
      response_headers=p_response_headers,response_body_excerpt=left(p_response_body_excerpt,2000),error_code=null,updated_at=now()
    where id=p_delivery_id;
  elsif v_attempt>=10 then
    update integration.webhook_deliveries set status='dead_letter',response_status=p_response_status,response_headers=p_response_headers,
      response_body_excerpt=left(p_response_body_excerpt,2000),error_code=coalesce(p_error_code,'delivery_failed'),updated_at=now()
    where id=p_delivery_id;
  else
    update integration.webhook_deliveries set status='retrying',response_status=p_response_status,response_headers=p_response_headers,
      response_body_excerpt=left(p_response_body_excerpt,2000),error_code=coalesce(p_error_code,'delivery_failed'),
      next_attempt_at=now() + make_interval(secs => least(3600, power(2,greatest(v_attempt,1))::integer * 10)),updated_at=now()
    where id=p_delivery_id;
  end if;
end;
$$;

revoke execute on function integration.claim_webhook_deliveries(text,integer) from public,anon,authenticated;
revoke execute on function integration.complete_webhook_delivery(uuid,boolean,integer,jsonb,text,text) from public,anon,authenticated;
grant execute on function integration.claim_webhook_deliveries(text,integer) to service_role;
grant execute on function integration.complete_webhook_delivery(uuid,boolean,integer,jsonb,text,text) to service_role;

create or replace function integration.replay_webhook_delivery(p_delivery_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, integration, app, audit
as $$
declare v_delivery integration.webhook_deliveries%rowtype;
begin
  select * into v_delivery from integration.webhook_deliveries where id=p_delivery_id for update;
  if not found then raise exception 'delivery_not_found'; end if;
  perform app.require_permission(v_delivery.organization_id,'integration.manage');
  update integration.webhook_deliveries set status='pending',attempt_count=0,next_attempt_at=now(),delivered_at=null,error_code=null,updated_at=now() where id=p_delivery_id;
  perform audit.write_log(v_delivery.organization_id,'webhook.replayed','webhook_delivery',p_delivery_id,null,jsonb_build_object('status','pending'));
end;
$$;
grant execute on function integration.replay_webhook_delivery(uuid) to authenticated,service_role;

-- pg_cron jobs are installed explicitly in hosted environments after extension availability is verified.
comment on function dispatch.expire_offers(integer) is 'Run every minute from pg_cron or a protected scheduler.';
comment on function integration.materialize_webhook_deliveries(integer) is 'Run frequently to materialize transactional outbox events.';

commit;
