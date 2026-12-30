"""Pinned migration payload proposals and permission observations, never DDL.

Catalog declarations, token declarations and installed client routing are not
proof of the DEV migration executor. No network or elevation entrypoint exists.
"""
from pathlib import Path

import d1_integration_offline_v01 as integrated

ROOT = integrated.ROOT
need = integrated.need
SOURCES = {
    'APPLY_DENY':('supabase/proposals/progress_media_storage_deny_v01.sql',
                  'noura_m3_d1_v03_storage_deny_20261208'),
    'APPLY_RPC':('supabase/proposals/progress_media_grants_v01.sql',
                 'noura_m3_d1_v03_media_grants_20261208')}
GUARD = """-- OFFLINE PROPOSED EXECUTOR GUARD; NOT EXECUTED OR DB-VERIFIED.
DO $noura_executor_guard_v01$
BEGIN
 IF current_user <> 'postgres' OR pg_catalog.current_setting('transaction_read_only')::boolean THEN
  RAISE EXCEPTION 'NOURA migration executor/read-only mismatch';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
     WHERE n.nspname='storage' AND c.relname IN ('objects','buckets') AND c.relkind='r' AND c.relrowsecurity) <> 2 THEN
  RAISE EXCEPTION 'NOURA migration storage RLS unavailable';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_roles WHERE rolname IN ('anon','authenticated')) <> 2
 OR EXISTS (SELECT 1 FROM pg_catalog.pg_roles r WHERE r.rolname IN ('anon','authenticated')
     AND (r.rolsuper OR r.rolbypassrls OR pg_catalog.pg_has_role(r.oid,'service_role','MEMBER')
       OR EXISTS(SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
         WHERE n.nspname='storage' AND c.relname IN ('objects','buckets')
         AND pg_catalog.pg_has_role(r.oid,c.relowner,'MEMBER')))) THEN
  RAISE EXCEPTION 'NOURA migration client-role graph unsafe';
 END IF;
 -- Does NOT claim ownership/supautils execution permission. PostgreSQL must
 -- enforce actual privileges on each original DDL statement, within its transaction.
END;
$noura_executor_guard_v01$;
"""


def migration_proposal(slot):
    need(slot in SOURCES)
    source,name = SOURCES[slot]
    old = integrated.read(integrated.PREDECESSOR)
    need(integrated.sha(ROOT/source)==old['SQL_sha256'][source])
    original = (ROOT/source).read_text(encoding='utf-8')
    marker = '\nBEGIN;\n'
    need(marker in original and '$noura_executor_guard_v01$' not in original)
    prefix,suffix = original.split(marker,1)
    query = prefix+marker+GUARD+suffix
    args = {'project_id':integrated.observer.PROJECT['id'],'name':name,'query':query}
    return {'kind':'NOURA_MIGRATION_PROPOSAL_OFFLINE_V01','slot':slot,
        'tool':'mcp__supabase_noura_scoped__apply_migration','arguments':args,
        'arguments_sha256':integrated.observer.digest(args),'source':source,
        'original_SQL_sha256':old['SQL_sha256'][source],
        'guard_sha256':integrated.observer.digest(GUARD),
        'guard_DB_tested':False,'executor_proven':False,'mutation_permitted':False,
        'live_allowed':False,'new_manifest_and_owner_start_required':True}


def permission_observation(audit,*,token_declaration=None,executor_claim=None,client_read_only=None):
    need(client_read_only is None or type(client_read_only) is bool)
    summary = integrated.observer.audit_observation(audit,integrated.read(integrated.BLUEPRINT))
    declared = False
    if token_declaration is not None:
        # Metadata only; never accepts token bytes, environment or credentials.
        need(type(token_declaration) is dict and set(token_declaration)=={
            'kind','project_id','project_only','database_read','migrations_write','database_write'})
        need(token_declaration['kind']=='OWNER_DECLARED_EXISTING_SCOPE_NOT_REVALIDATED')
        need(token_declaration['project_id']==integrated.observer.PROJECT['id'])
        need(all(type(token_declaration[x]) is bool for x in ('project_only','database_read','migrations_write','database_write')))
        declared = token_declaration['project_only'] and token_declaration['database_read'] and token_declaration['migrations_write']
    need(executor_claim is None or (type(executor_claim) is dict and set(executor_claim)=={'kind'}
         and executor_claim['kind'] in {'UNAVAILABLE','SYNTHETIC_TEST_ONLY','CATALOG_DECLARATION_ONLY'}))
    return {'kind':'NOURA_MIGRATION_PERMISSION_OBSERVATION_OFFLINE_V01',
        'actual_observer':summary['observed_current_user'],
        'observer_policy_owner_ok':summary['preconditions']['policy_owner_ok'],
        'catalog_executor':'postgres','catalog_executor_sha256':summary['catalog_executor_sha256'],
        'catalog_declaration_observed':summary['declaration_observed'],
        'minimum_token_scope_declared_not_revalidated':declared,
        'client_global_read_only_mode':client_read_only,
        'executor_permission_proven':False,'provider_executor_attestation':'UNAVAILABLE',
        'in_payload_guard_status':'PROPOSED_UNEXECUTED_NOT_DB_VERIFIED',
        'actual_DDL_tested':False,'mutation_permitted':False,'live_allowed':False,
        'token_elevation_requested':False,'direct_SQL_fallback_allowed':False,
        'blockers':(['CLIENT_READONLY_MODE_BLOCKS_MIGRATION'] if client_read_only is True else [])+
                   ['DEV_MIGRATION_EXECUTOR_UNPROVEN','NEW_GUARDED_ARGUMENT_HASHES_NOT_APPROVED',
                    'OFFLINE_ONLY_NO_OWNER_START'],
        'next_step_proposed':'Review guarded payload in a separately authorized environment; no probe sent here'}


if __name__=='__main__':
    print('{"status":"MIGRATION_PROPOSAL_LIBRARY_ONLY","DEV_calls":0,"mutation_permitted":false}')
