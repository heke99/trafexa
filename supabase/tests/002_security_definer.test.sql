begin;
create extension if not exists pgtap;
select plan(4);
select is((select count(*)::integer from information_schema.routine_privileges where grantee in ('PUBLIC','anon','authenticated') and routine_schema in ('app','fleet','dispatch','tracking','documents','billing','integration','audit','configuration') and privilege_type='EXECUTE'),0,'no public internal routine execution');
select ok(exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='dispatch' and p.proname='accept_offer_hardened' and p.prosecdef),'acceptance is security definer');
select ok(exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='api' and p.proname='require_principal' and p.prosecdef),'principal gate is security definer');
select ok(exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='api' and p.proname='dependency_readiness'),'dependency readiness exists');
select * from finish();
rollback;
