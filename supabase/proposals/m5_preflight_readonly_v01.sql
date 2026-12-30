-- M5-R1. Candidate inventory only. Never run as a migration.
-- Requires a separately authorized noura-dev connection and reviewed SQL hash.
-- No execution of application RPCs, no auth or user tables, no row samples.
begin read only;
set local statement_timeout='5s';
set local lock_timeout='1s';
with expected(ns,fn) as (values
 ('public','search_foods'),('public','log_food_entry'),
 ('public','read_workout_timezone'),('public','read_workout_calendar'),
 ('public','read_workout_snapshot'),('public','preview_workout_session'),
 ('public','execute_workout_session'),('public','lookup_workout_receipt'),
 ('public','read_progress_context'),('public','read_progress_snapshot'),
 ('public','preview_progress_mutation'),('public','execute_progress_mutation'),
 ('public','lookup_progress_receipt'),('noura_progress_api','owner'),
 ('public','m5_food_action_v1')
)
select e.ns,e.fn,p.oid is not null as present,
 pg_catalog.pg_get_function_identity_arguments(p.oid) as arg_types,
 pg_catalog.pg_get_function_result(p.oid) as return_type,
 p.prosecdef as definer,
 pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
 pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_execute,
 pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
 pg_catalog.pg_get_functiondef(p.oid),'UTF8')),'hex') as deployed_definition_sha256
from expected e left join pg_catalog.pg_namespace n on n.nspname=e.ns
left join pg_catalog.pg_proc p on p.pronamespace=n.oid and p.proname=e.fn and p.prokind='f'
order by e.ns,e.fn,arg_types;
select c.relname,c.relrowsecurity,c.relforcerowsecurity,
 pg_catalog.has_table_privilege('anon',c.oid,'SELECT') as anon_read,
 pg_catalog.has_table_privilege('authenticated',c.oid,'SELECT') as auth_read,
 pg_catalog.has_table_privilege('authenticated',c.oid,'INSERT, UPDATE, DELETE') as any_direct_dml
from pg_catalog.pg_class c join pg_catalog.pg_namespace n on c.relnamespace=n.oid
where n.nspname='public' and c.relname in ('catalog_foods','food_log_entries','food_mutation_receipts')
order by c.relname;
with approved(k,r) as (values
 ('starter-v1-c01','fdc:2646170'),('starter-v1-c02','fdc:171477'),
 ('starter-v1-c04','fdc:173424'),('starter-v1-c16','fdc:169757'),
 ('starter-v1-c26','fdc:1105314'),('starter-v1-c39','fdc:171413')
)
select count(*) as published,
 count(a.k) as matching_pairs, count(distinct a.k) as matching_keys
from public.catalog_foods f left join approved a
on f.catalog_key=a.k and f.source_reference=a.r and f.source_type='usda_fdc'
where f.review_status='published' and f.retired_at is null and f.published_at is not null;
rollback;
