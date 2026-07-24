begin;
create extension if not exists pgtap;
select plan(15);

select ok(
  to_regprocedure('api.start_dispatch_command(uuid,uuid,uuid,bigint,text,text,uuid,uuid,text,text)') is not null,
  'canonical dispatch facade signature exists'
);
select ok(
  to_regprocedure('api.accept_offer_command(uuid,uuid,bigint,text,uuid,text,text)') is not null,
  'canonical offer acceptance facade signature exists'
);
select ok(
  to_regprocedure('api.submit_assignment_event_command(uuid,uuid,text,text,text,bigint,uuid,timestamptz,bigint,integer,jsonb,uuid,text,text)') is not null,
  'stop-aware assignment event facade signature exists'
);
select ok(
  to_regprocedure('api.complete_assignment_command(uuid,uuid,bigint,uuid,uuid,text,text)') is not null,
  'assignment completion command exists'
);
select ok(
  to_regprocedure('api.confirm_transport_order_command(uuid,uuid,bigint,text,uuid,uuid,text,text)') is not null,
  'confirm transport command exists'
);
select ok(
  to_regprocedure('api.ready_transport_order_command(uuid,uuid,bigint,text,uuid,uuid,text,text)') is not null,
  'ready-for-dispatch command exists'
);
select ok(
  exists(select 1 from information_schema.tables where table_schema='fleet' and table_name='driver_vehicle_shifts'),
  'canonical driver vehicle binding table exists'
);
select ok(
  exists(select 1 from pg_trigger where tgname='driver_vehicle_shifts_validate_binding' and not tgisinternal),
  'driver vehicle binding consistency trigger exists'
);
select ok(
  exists(select 1 from pg_trigger where tgname='assignments_validate_active_resources' and not tgisinternal),
  'active assignments serialize on driver and vehicle resources'
);
select ok(
  exists(select 1 from information_schema.columns where table_schema='tracking' and table_name='tracking_events' and column_name='stop_id'),
  'tracking events are stop-aware'
);
select ok(
  exists(select 1 from information_schema.columns where table_schema='documents' and table_name='proof_of_delivery' and column_name='verification_status'),
  'POD verification lifecycle exists'
);
select ok(
  exists(select 1 from pgmq.meta where queue_name='billing_calculations'),
  'billing calculation queue exists'
);
select ok(
  position('from fleet.driver_vehicle_shifts' in lower(pg_get_functiondef('dispatch.start_dispatch_engine(uuid,uuid,uuid,bigint,text,text,uuid,uuid,text,text)'::regprocedure)))>0,
  'dispatch candidate generation uses active bindings'
);
select ok(
  position('p_sequence_number<>coalesce' in replace(lower(pg_get_functiondef('dispatch.submit_assignment_event_canonical(uuid,uuid,text,text,text,bigint,uuid,timestamptz,bigint,integer,jsonb,uuid,text,text)'::regprocedure)),' ',''))>0,
  'assignment event sequence must be contiguous'
);
select ok(
  not has_function_privilege('authenticated','api.complete_assignment_command(uuid,uuid,bigint,uuid,uuid,text,text)','EXECUTE'),
  'canonical commands remain service-role only'
);

select * from finish();
rollback;
