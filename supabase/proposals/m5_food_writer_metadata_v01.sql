-- M5 Food diagnosis. Catalog metadata only. No invocation, row or role changes.
begin read only;
set local search_path = pg_catalog;
set local statement_timeout = '5s';
set local lock_timeout = '1s';
with writer as (
  select p.* from pg_catalog.pg_proc p
  where p.oid=pg_catalog.to_regprocedure(
    'public.log_food_entry(uuid,uuid,uuid,uuid,numeric,date,text,integer,time without time zone,uuid)')
), m5 as (
  select p.* from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid=p.pronamespace
  where n.nspname='noura_m5' and p.proname='m5_food_action_v1'
    and oidvectortypes(p.proargtypes)='text, uuid, uuid, date, numeric, text, uuid, integer'
), targets as (
  select c.* from pg_catalog.pg_class c
  where c.relnamespace=pg_catalog.to_regnamespace('public')
    and c.relname in ('food_log_entries','food_mutation_receipts')
), shape as (
  select c.relname, a.attnum::integer as pos,
    jsonb_build_array(a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,
                     a.attidentity,a.attgenerated,pg_get_expr(d.adbin,d.adrelid)) as item
  from targets c join pg_attribute a on a.attrelid=c.oid
  left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
  where a.attnum>0 and not a.attisdropped
), rules as (
  select c.relname, con.conname, pg_get_constraintdef(con.oid,false) as body
  from targets c join pg_constraint con on con.conrelid=c.oid
)
select
  current_setting('transaction_read_only')='on' as read_only,
  (select count(*)=1 from pg_proc p where p.pronamespace=to_regnamespace('public')
    and p.proname='log_food_entry') as unique_writer,
  (select count(*)=1 from writer w join m5 m on m.proowner=w.proowner
    where w.proowner=to_regrole('postgres') and m.prosecdef and w.prosecdef
    and not w.proisstrict and not m.proisstrict and w.provolatile='v' and m.provolatile='v'
    and has_function_privilege(m.proowner,w.oid,'EXECUTE')
    and pg_get_function_result(w.oid)='TABLE(resource_id uuid, result_version integer, replayed boolean)'
    and encode(sha256(convert_to(replace(w.prosrc,E'\r\n',E'\n'),'UTF8')),'hex')=
        '92b3a353eb10d21ee4fa9cbd4916ecb31f954822f8e101aff5347faa58c5c68c'
    and encode(sha256(convert_to(replace(m.prosrc,E'\r\n',E'\n'),'UTF8')),'hex')=
        '42aecb94f32391394d0ebbe7ff2025ddc8f57d167a1be79d23af6a8b8aa2b882') as contracts,
  (select count(*)=2 from targets t join writer w on w.proowner=t.relowner
    where t.relkind='r' and t.relrowsecurity and not t.relforcerowsecurity
    and has_table_privilege(w.proowner,t.oid,'INSERT')
    and has_table_privilege(w.proowner,t.oid,'SELECT')) as writer_access,
  (select count(*)=2 from targets t where not exists (
    select 1 from pg_roles r where r.rolname in ('anon','authenticated')
      and (has_any_column_privilege(r.oid,t.oid,'INSERT,UPDATE') or has_table_privilege(r.oid,t.oid,'DELETE'))
  ) and (select count(*) from pg_roles where rolname in ('anon','authenticated'))=2) as direct_writes_closed,
  not exists (select 1 from targets t join pg_trigger g on g.tgrelid=t.oid
    where not g.tgisinternal and (g.tgtype & 4)<>0 and g.tgenabled<>'D') as no_extra_insert_trigger,
  not exists (select 1 from targets t join pg_rewrite r on r.ev_class=t.oid
    where r.ev_type='3' and r.ev_enabled<>'D') as no_insert_rule,
  (select count(*)=2 from targets t join pg_index i on i.indrelid=t.oid
    where i.indisunique and i.indisprimary and i.indisvalid and i.indisready)
    and not exists (select 1 from targets t join pg_index i on i.indrelid=t.oid
      where (i.indisunique and not i.indisprimary) or i.indisexclusion) as expected_unique_indexes,
  (select encode(sha256(convert_to(jsonb_agg(jsonb_build_array(relname,item)
    order by relname collate "C",pos)::text,'UTF8')),'hex') from shape) as columns_sha256,
  (select encode(sha256(convert_to(jsonb_agg(jsonb_build_array(relname,conname,body)
    order by relname collate "C",conname collate "C")::text,'UTF8')),'hex') from rules) as constraints_sha256;
rollback;
