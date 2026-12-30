"""Offline D2 payload compiler/checker. No network, keys, SQL execution or launcher.

Combines six immutable reviewed proposals into ONE guarded transaction. This is
not a D1 retry or an executable owner grant; live dispatch requires new review.
"""
import ast
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
FILES = {
    'supabase/proposals/progress_media_storage_deny_v01.sql': '564fb71f79514acccf60f336141e57a7ec5a793eb3ff81b95aafe9e87a970397',
    'supabase/proposals/progress_media_grants_v01.sql': '2ca3990cdc6865249e19e931c6a2901ebdf1bd3a299839eff908ffba0311855a',
    'supabase/proposals/progress_photo_upload_intents.sql': '22349092cb64310a1e53feaa2bde6ce33fc96356f3c06569636badf8aa2f6865',
    'supabase/proposals/progress_photo_upload_lookup.sql': 'fedd690f10e367715e12a5c62d84e9683565241c748b5d8377d5cc5e1013129a',
    'supabase/proposals/progress_photo_erasure.sql': 'b4b5a1ad5d870ba906f1711a5a595e5a8bbc3e7ead9eb1198f9d44dc75aa2914',
    'supabase/proposals/progress_photo_erasure_client_lookup.sql': 'f9003d67958557cbc5db246656f4d38a71cf46cad1650e5bb92a1fbb6c5255e7',
}
GUARD_FILE = 'tools/progress_runtime/d1_migration_permission_offline_v01.py'
GUARD_HASH = 'a12a492b1b427f82231cdfa1adaff5501426e2f28a483dacf19fb17a100f8e01'
BUNDLE = 'supabase/proposals/progress_media_dev_d2_bundle.sql'
MANIFEST = 'docs/m3/PROGRESS_M3_DEV_D2_MANIFEST_20261210.json'
AUDIT = 'tools/progress_runtime/media_dev_d2_audit.READONLY.sql'
PROJECT = 'wuhxwgbhioooibquvbrt'
POST = """
DO $d2_closed_post$
DECLARE target regclass; relation_name text; n bigint;
BEGIN
 IF (SELECT count(*) FROM noura_media_private.runtime_config)<>1
 OR EXISTS(SELECT 1 FROM noura_media_private.runtime_config WHERE enabled) THEN
  RAISE EXCEPTION 'D2 closed-runtime invariant failed';
 END IF;
 FOREACH relation_name IN ARRAY ARRAY['normalizer_builds','normalized_artifacts',
  'read_grants','photo_upload_jobs','photo_writer_fences','photo_erasure_jobs'] LOOP
  target:=to_regclass('noura_media_private.'||relation_name);
  IF target IS NULL THEN RAISE EXCEPTION 'D2 relation missing'; END IF;
  EXECUTE format('SELECT count(*) FROM %s',target) INTO n;
  IF n<>0 THEN RAISE EXCEPTION 'D2 must not create application rows'; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace ns
  ON ns.oid=c.relnamespace WHERE ns.nspname='noura_media_private' AND c.relkind='r'
  AND c.relrowsecurity)<>7 THEN RAISE EXCEPTION 'D2 private RLS invariant failed'; END IF;
 IF EXISTS(SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns
  ON ns.oid=p.pronamespace WHERE ns.nspname IN('noura_media_api','noura_media_private')
  AND (has_function_privilege('anon',p.oid,'EXECUTE')
    OR has_function_privilege('authenticated',p.oid,'EXECUTE'))) THEN
  RAISE EXCEPTION 'D2 client function access forbidden';
 END IF;
 IF has_function_privilege('service_role',
  'noura_media_api.claim_progress_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE')
 OR has_function_privilege('service_role',
  'noura_media_private.claim_photo_upload(uuid,uuid,bigint,uuid,integer,text,integer,integer,integer,text,text)','EXECUTE') THEN
  RAISE EXCEPTION 'D2 unfenced writer grant forbidden';
 END IF;
 IF EXISTS(SELECT 1 FROM storage.buckets WHERE id='progress-private' OR name='progress-private')
 OR EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='progress-private') THEN
  RAISE EXCEPTION 'D2 bucket must be created separately, empty, after SQL';
 END IF;
END;
$d2_closed_post$;
"""


def sha(value):
    return hashlib.sha256(value).hexdigest()


def checked(root, name, expected):
    data = (root / name).read_bytes()
    if sha(data) != expected:
        raise ValueError('D2 source mismatch: ' + name)
    return data.decode('utf-8').replace('\r\n', '\n')


def body(text):
    # Fixed-hash proposals only, NOT a general SQL rewriter/parser. Each known
    # source has exactly one line-delimited outer transaction pair. Function
    # BEGIN/END blocks are kept verbatim inside their dollar-quoted bodies.
    if ('\nBEGIN;\n' not in text
            or len(re.findall(r'^BEGIN;$', text, re.MULTILINE)) != 1
            or len(re.findall(r'^COMMIT;$', text, re.MULTILINE)) != 1
            or not text.rstrip().endswith('\nCOMMIT;')):
        raise ValueError('D2 unexpected transaction boundary')
    return text.split('\nBEGIN;\n', 1)[1].rstrip()[:-len('COMMIT;')].rstrip() + '\n'


def audit_query(root=ROOT):
    old = checked(Path(root), 'tools/progress_runtime/d1_readonly_audit_v01.READONLY.sql',
                  'f78acb0f72ab5403e56434ba757bba7a9b36490ddd2bfcc591a078d0e7c7791d').rstrip()
    if not old.endswith(';'):
        raise ValueError('D2 old audit terminator mismatch')
    # A zero behind RLS is NOT authoritative absence. A non-privileged observer
    # may return NULL/unverified; do not grant extra rights to make it pass.
    return ('-- NEW READ-ONLY D2 projection; no application/Auth bodies or writes.\n'
        'WITH previous_audit AS MATERIALIZED (\n' + old[:-1] + '''
), visibility AS (
 SELECT count(*)=7 AND bool_and(has_table_privilege(current_user,c.oid,'SELECT')
  AND ((SELECT rolsuper OR rolbypassrls FROM pg_catalog.pg_roles WHERE rolname=current_user)
    OR (NOT c.relforcerowsecurity AND pg_has_role(current_user,c.relowner,'USAGE')))) AS authoritative
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace ns ON ns.oid=c.relnamespace
 WHERE ns.nspname='noura_media_private' AND c.relkind='r'
)
SELECT jsonb_build_object('kind','D2_READONLY_MEDIA_STATE_V01',
 'd1',a.d1_readonly_audit,'count_visibility_verified',v.authoritative,
 'function_count',(SELECT count(*) FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns
  ON ns.oid=p.pronamespace WHERE ns.nspname IN('noura_media_api','noura_media_private')),
 'function_body_sha256_lf',(SELECT coalesce(jsonb_object_agg(ns.nspname||'.'||p.proname,
  encode(sha256(convert_to(replace(p.prosrc,E'\\r\\n',E'\\n'),'UTF8')),'hex')),'{}'::jsonb)
  FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace ns ON ns.oid=p.pronamespace
  WHERE ns.nspname IN('noura_media_api','noura_media_private')),
 'upload_job_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_upload_jobs',true,false,'')))[1]::text)::bigint ELSE NULL END,
 'writer_fence_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_writer_fences',true,false,'')))[1]::text)::bigint ELSE NULL END,
 'erasure_job_rows',CASE WHEN v.authoritative THEN
  ((xpath('/table/row/n/text()',query_to_xml('SELECT count(*) AS n FROM noura_media_private.photo_erasure_jobs',true,false,'')))[1]::text)::bigint ELSE NULL END
) AS d2_readonly_audit FROM previous_audit a CROSS JOIN visibility v;
''')


def compile_package(root=ROOT):
    root = Path(root)
    source = checked(root, GUARD_FILE, GUARD_HASH)
    assignments = [n.value for n in ast.parse(source).body if isinstance(n, ast.Assign)
                   and any(isinstance(t, ast.Name) and t.id == 'GUARD' for t in n.targets)]
    if len(assignments) != 1:
        raise ValueError('D2 executor guard unavailable')
    guard = ast.literal_eval(assignments[0])  # Never import old live modules.
    sections = []; functions = {}
    for name, expected in FILES.items():
        text = checked(root, name, expected)
        sections.append('-- SOURCE ' + name + ' SHA256 ' + expected + '\n' + body(text))
        definitions = list(re.finditer(r'CREATE FUNCTION\s+(\w+\.\w+)\([\s\S]*?\bAS\s+(\$\w*\$)([\s\S]*?)\2', text))
        if len(definitions) != len(re.findall(r'CREATE FUNCTION\s', text)):
            raise ValueError('D2 function source extraction incomplete')
        for match in definitions:
            if match[1] in functions:
                raise ValueError('D2 overloaded/duplicate function not reviewed')
            functions[match[1]] = sha(match[3].encode())
    sql = ('-- NEW OFFLINE D2 PROPOSAL. NOT APPLIED. Historical sources unchanged.\n'
           'BEGIN;\nSET LOCAL search_path=\'\';\nSET LOCAL lock_timeout=\'2s\';\n'
           'SET LOCAL statement_timeout=\'30s\';\n'
           "SELECT pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('noura-media-dev-d2',0));\n"
           + guard + '\n' + '\n'.join(sections) + POST + '\nCOMMIT;\n')
    steps = []
    for suffix in ['PRE', 'POST']:
        steps.extend([{'slot': f'{kind}_{suffix}', 'phase': suffix, 'mutation': False}
                      for kind in ['PROJECT', 'NAMESPACE', 'AUDIT', 'REST_CONFIG', 'STORAGE_CONFIG', 'BUCKET']])
        if suffix == 'PRE':
            steps.extend([{'slot': 'APPLY_BUNDLE', 'phase': 'MUTATION', 'mutation': True},
                          {'slot': 'BUCKET_CREATE', 'phase': 'MUTATION', 'mutation': True}])
    bucket = {'id': 'progress-private', 'name': 'progress-private', 'public': False,
              'type': 'STANDARD', 'versioning_status': 'DISABLED',
              'allowed_mime_types': ['image/jpeg'], 'file_size_limit': 5242880}
    for step in steps:
        slot = step['slot']
        if slot.startswith('PROJECT'):
            step.update(tool='mcp__supabase_noura_scoped__get_project')
        elif slot.startswith(('NAMESPACE', 'AUDIT')):
            step.update(tool='mcp__supabase_noura_scoped__execute_sql')
        elif slot == 'APPLY_BUNDLE':
            step.update(tool='mcp__supabase_noura_scoped__apply_migration')
        else:
            kind = slot.rsplit('_', 1)[0]
            host = 'api.supabase.com' if kind in ('REST_CONFIG', 'STORAGE_CONFIG') else PROJECT + '.supabase.co'
            path = {'REST_CONFIG': '/v1/projects/' + PROJECT + '/postgrest',
                    'STORAGE_CONFIG': '/v1/projects/' + PROJECT + '/config/storage',
                    'BUCKET': '/storage/v1/bucket/progress-private'}[kind]
            step.update(tool='private_https', method='GET', host=host, path=path)
            if slot == 'BUCKET_CREATE':
                step.update(method='POST', path='/storage/v1/bucket')
    manifest = {
        'kind': 'NOURA_NEW_DEV_D2_CLOSED_MEDIA_PROPOSAL', 'date': '2026-12-10',
        'status': 'READY_FOR_SCOPE_REVIEW_NOT_AUTHORIZED_TO_RUN',
        'project': {'id': PROJECT, 'name': 'noura-dev'},
        'connection': 'supabase_noura_scoped', 'execution_authorized': False,
        'input_collection_authorized': False, 'old_D1_replay_allowed': False,
        'bundle_file': BUNDLE, 'bundle_sha256': sha(sql.encode()),
        'audit_file': AUDIT, 'audit_sha256': sha(audit_query(root).encode()),
        'immutable_SQL_sources_sha256': FILES, 'guard_source_sha256': GUARD_HASH,
        'expected_function_body_sha256_lf': functions,
        'slots': steps, 'max_caller_slots': 14, 'max_mutations': 2,
        'caller_count_not_provider_internal_HTTP_count': True,
        'automatic_retry': False, 'metadata_max_age_seconds': 300,
        'migration': {'tool': 'mcp__supabase_noura_scoped__apply_migration',
                      'name': 'noura_m3_media_d2_disabled_20261210',
                      'project_id': PROJECT, 'query_file': BUNDLE,
                      'query_sha256': sha(sql.encode())},
        'bucket_create': {'method': 'POST', 'host': PROJECT + '.supabase.co',
                          'path': '/storage/v1/bucket', 'body': bucket},
        'executor_permission_preproven': False, 'guard_DB_tested': False,
        'binding': 'Manual declared-step dispatch; no shipped live launcher or owner grant',
        'private_https_adapter': {
            'file': 'tools/progress_runtime/media_dev_d2_https.py',
            'sha256': sha((root / 'tools/progress_runtime/media_dev_d2_https.py').read_bytes()),
            'scope': 'Existing observer binding; caller-owned new D2 admission/claim/secret console still required'},
        'private_bridge_D2_binding_verified': False,
        'scope_review_is_not_start_approval': True,
        'start_blockers': ['New D2 owner grant and single-use claim absent',
            'D2 private HTTPS bridge binding must be reviewed before key input',
            'Executor permission and composed SQL guard not pre-proven'],
        'read_only_sources': {
            'tools/progress_runtime/d1_readonly_namespace_v01.READONLY.sql': '142501f1e71591d8223deb749e340365e314cf96f4119397957aeccb339cd058',
            'tools/progress_runtime/d1_readonly_audit_v01.READONLY.sql': 'f78acb0f72ab5403e56434ba757bba7a9b36490ddd2bfcc591a078d0e7c7791d'},
        'historical_namespace': {'count': 34, 'stable_sha256': 'a4d954d1983fd5310be888f37dd23d6732fc54529c281ba2824468a109714221'},
        'required_preconditions': ['Fresh exact project ACTIVE_HEALTHY',
            'M2 idle until postflight; no concurrent deployment/writers',
            'Original34 foundation namespace stable; no media schemas/target policies',
            'Fresh REST config excludes both media schemas; API config unchanged',
            'Storage supports private STANDARD and never-enabled DISABLED versioning',
            'Fresh exact NoSuchBucket semantic signal; HTTP400 alone is insufficient',
            'No role/token elevation; DB guard and real privileges may reject safely'],
        'required_postconditions': ['All6source function bodies/ACL/RLS match new catalog plan',
            'Exactly1new declared migration history entry; old migration history unchanged',
            'Media runtime false; exactly1disabled config row;6application tables empty',
            'Unfenced service claim grants withdrawn; fenced actor ports service-only',
            'Private empty bucket matches policy; no Storage objects',
            'Original34 namespace/data API config unchanged; authoritative count visibility proven'],
        'forbidden': ['App Auth', 'fixtures/images/objects', 'endpoint/worker deploy',
                      'PostgREST schema exposure', 'build enable/register', 'gate activation',
                      'role/token privilege changes', 'clock/Auth TTL changes',
                      'Android install/run', 'rollback drops/data deletion'],
        'uncertainty_policy': 'Stop writes; preserve consumed claim/result; mandatory bounded postflight; no retry/repair/rollback. Incomplete visibility is UNVERIFIED, never PASS.',
        'not_product_acceptance': True, 'M3': 'PARTIAL',
    }
    for name, expected in manifest['read_only_sources'].items():
        checked(root, name, expected)
    return sql, manifest


def check(root=ROOT):
    sql, manifest = compile_package(root)
    if (Path(root) / BUNDLE).read_text(encoding='utf-8') != sql:
        raise ValueError('D2 bundle changed')
    if json.loads((Path(root) / MANIFEST).read_text(encoding='utf-8')) != manifest:
        raise ValueError('D2 manifest changed')
    if (Path(root) / AUDIT).read_text(encoding='utf-8') != audit_query(root):
        raise ValueError('D2 audit changed')
    return manifest


def request_arguments(slot, root=ROOT):
    """Exact reviewable request arguments only. Never dispatch a tool/request."""
    manifest = check(root)
    matches = [s for s in manifest['slots'] if s['slot'] == slot]
    if len(matches) != 1:
        raise ValueError('D2 slot not declared')
    step = matches[0]
    if slot.startswith('PROJECT'):
        args = {'id': PROJECT}
    elif slot.startswith(('NAMESPACE', 'AUDIT')):
        query = (Path(root) / next(iter(manifest['read_only_sources']))).read_text(encoding='utf-8') if slot.startswith('NAMESPACE') else audit_query(root)
        args = {'project_id': PROJECT, 'query': query}
    elif slot == 'APPLY_BUNDLE':
        args = {'project_id': PROJECT, 'name': manifest['migration']['name'],
                'query': (Path(root) / BUNDLE).read_text(encoding='utf-8')}
    else:
        args = {k: step[k] for k in ['method', 'host', 'path']}
        args['body'] = manifest['bucket_create']['body'] if slot == 'BUCKET_CREATE' else None
    return {'tool': step['tool'], 'arguments': args}


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', required=True)
    parser.parse_args()
    value = check()
    print(json.dumps({'status': 'OFFLINE_PACKAGE_MATCH', 'caller_slots': 14,
                      'guard_DB_tested': False, 'execution_authorized': False}))
