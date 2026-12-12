"""Pure, filtered D2 postflight comparisons. No DB, credentials or dispatch.

Known source/header/ACL checks are automatic. New relation constraints/indexes
require an explicit, bound operator signoff; absence of evidence is UNVERIFIED.
"""
from copy import deepcopy
import json
import re

import media_dev_d2_channel as c
from d1_postflight_offline_v03 import definition_fp

MANUAL = ('new_table_columns_defaults_reviewed', 'all_constraints_indexes_reviewed',
          'exact_relation_inventory_reviewed')
TABLES = {'runtime_config', 'normalizer_builds', 'normalized_artifacts', 'read_grants',
          'photo_upload_jobs', 'photo_writer_fences', 'photo_erasure_jobs'}
PRIVATE_SERVICE = {'authorize_read', 'mint_grant', 'publish_artifact', 'reserve_photo_upload',
                   'begin_photo_processing', 'publish_photo_job', 'lookup_photo_upload'}


def expected_claim(grant):
    """Historical identity only; never a permit or an active Journal instance."""
    return {'kind': 'D2_ONE_SHOT_CLAIM_V01', 'run_id': grant['run_id'], 'input_id': grant['input_id'],
        'grant_sha256': c.digest(grant), 'packet_sha256': grant['packet_sha256'],
        'manifest_sha256': grant['manifest_sha256'], 'mode': grant['mode'], **c.FLAGS}


def archive_records(root, grant, seal):
    """Read-only late postflight, even after grant expiry. Cannot dispatch/reopen."""
    claim = expected_claim(grant)
    c.need(c.decode((root/'claim.json').read_bytes()) == claim)
    registry = c.verify(c.decode((root.parent/('input-'+grant['input_id']+'.json')).read_bytes()), seal)
    c.need(registry == {'kind': 'D2_INPUT_ID_ONE_SHOT_V01', 'run_id': grant['run_id'],
        'input_id': grant['input_id'], 'grant_sha256': c.digest(grant)})
    files = sorted(p.name for p in root.iterdir())
    c.need(set(files) == {'claim.json', *[f'event-{i:04d}.json' for i in range(len(files)-1)]})
    previous, records, intents, dispatches = c.digest(claim), {}, set(), set()
    for index in range(len(files)-1):
        event = c.verify(c.decode((root/f'event-{index:04d}.json').read_bytes()), seal)
        c.need(set(event) == {'sequence', 'previous_sha256', 'claim_sha256', 'action', 'data'})
        c.need(type(event['sequence']) is int and event['sequence'] == index and event['previous_sha256'] == previous and event['claim_sha256'] == c.digest(claim))
        action, data = event['action'], event['data']
        c.need(action in {'INPUT_STARTED', 'INTENT', 'DISPATCH', 'OUTCOME', 'STOP', 'BOUND', 'CLOSED'})
        if action in ('INTENT', 'DISPATCH', 'OUTCOME'):
            slot = data['slot']; c.need(slot in c.SLOTS)
            if action == 'INTENT':
                c.need(slot not in intents and data['request_sha256'] == c.digest(c.package.request_arguments(slot)))
                intents.add(slot)
            elif action == 'DISPATCH': c.need(slot in intents and slot in c.HTTP and slot not in dispatches); dispatches.add(slot)
            else: c.need(slot in intents and slot not in records); records[slot] = data
        previous = c.digest(event)
    return records


def row(raw):
    value = c.unwrap(raw)
    if type(value) is list:
        c.need(len(value) == 1 and type(value[0]) is dict and len(value[0]) == 1)
        value = next(iter(value[0].values()))
    c.need(type(value) is dict)
    return value


def header(value):
    match = re.search(r'\bAS\s+\$\w*\$', value, re.I)
    c.need(match is not None)
    value = value[:match.start()]
    tokens = re.findall(r"'(?:''|[^'])*'|\"(?:\"\"|[^\"])*\"|[A-Za-z_][A-Za-z_0-9]*|[^\s]", value)
    tokens = [t if t.startswith("'") else t.lower() for t in tokens]
    if tokens[:3] == ['create', 'or', 'replace']: tokens = ['create']+tokens[3:]
    output, index = [], 0
    while index < len(tokens):
        token = tokens[index]
        if token == 'volatile': index += 1; continue
        if tokens[index:index+2] == ['security', 'invoker']: index += 2; continue
        if token == 'set' and index+2 < len(tokens) and tokens[index+2] in ('to', '='):
            guc = tokens[index+1]
            if guc.strip('"') in ('timezone', 'search_path'): guc = guc.strip('"')
            output.extend(['set', guc, '=']); index += 3; continue
        output.append(token); index += 1
    return ''.join(output)


def source_functions(root=c.ROOT):
    result = {}
    for name, sha in c.package.FILES.items():
        text = c.package.checked(root, name, sha)
        for match in re.finditer(r'CREATE FUNCTION\s+(\w+\.\w+)\([\s\S]*?\bAS\s+(\$\w*\$)([\s\S]*?)\2', text):
            qname = match[1]; prefix = text[match.start():match.start(2)]
            result[qname] = {'header': header(prefix+'$f$'),
                'definer': 'SECURITY DEFINER' in prefix, 'language': re.search(r'LANGUAGE\s+(\w+)', prefix)[1]}
    c.need(len(result) == 27)
    return result


def new_columns(root=c.ROOT):
    """Only three immutable known declarations; not a general SQL parser."""
    result = {}
    for name, sha in c.package.FILES.items():
        text = c.package.checked(root, name, sha)
        for match in re.finditer(r'CREATE TABLE noura_media_private\.(photo_\w+) \(([\s\S]*?)\n\);', text):
            columns = []
            for line in match[2].splitlines():
                field = re.match(r'\s+(\w+)\s+(uuid|integer|text|timestamptz)\b(.*)', line)
                if field:
                    c.need('DEFAULT' not in field[3])
                    columns.append({'name': field[1], 'type': 'timestamp with time zone' if field[2] == 'timestamptz' else field[2],
                        'notnull': 'NOT NULL' in field[3] or 'PRIMARY KEY' in field[3], 'default': None})
            result[match[1]] = columns
    c.need({k: len(v) for k, v in result.items()} == {'photo_upload_jobs': 15, 'photo_writer_fences': 4, 'photo_erasure_jobs': 11})
    return result


def acl(value, expected):
    if value is None: return expected == {'postgres': 'arwdDxt'}  # Tables only: implicit owner ACL.
    if type(value) is not str or not value.startswith('{') or not value.endswith('}'): return False
    rights = {}
    for item in value[1:-1].split(','):
        m = re.fullmatch(r'([a-z_][a-z0-9_]*)=([A-Za-z]+)/postgres', item)
        if m is None or m[1] in rights: return False
        rights[m[1]] = set(m[2])
    # PG17 table owner may also have MAINTAIN; no non-owner rights are allowed.
    if expected == {'postgres': 'arwdDxt'}:
        return set(rights) == {'postgres'} and set('arwdDxt') <= rights['postgres'] <= set('arwdDxtm')
    return rights == {k: set(v) for k, v in expected.items()}


def namespace(raw, *, root=c.ROOT):
    value = row(raw); c.preflight.observer(value['observer'])
    snapshot = value['snapshot']; metadata = snapshot['sdk_read_metadata']; base = metadata['base']
    c.need(type(snapshot['media_absent']) is bool and type(snapshot['aliases_match']) is bool)
    ns = deepcopy(metadata['namespace'])
    for preview in ns['previews']: preview.pop('expired', None)
    migrations = base['migrations']; c.need(type(migrations) is list)
    c.need(all(type(x) is dict and set(x) == {'name', 'version'} and type(x['name']) is str
        and type(x['version']) is str and re.fullmatch(r'[A-Za-z0-9_]{1,128}', x['name'])
        and re.fullmatch(r'[0-9]{1,32}', x['version']) for x in migrations))
    name = c.package.check(root)['migration']['name']
    new = [x for x in migrations if x['name'] == name]
    old = [x for x in migrations if x['name'] != name]
    schema = {k: v for k, v in base['schema'].items() if k not in {'observed_at', 'postgres_version'}}
    return {'kind': 'D2_NAMESPACE_FILTERED_V01', 'namespace_sha256': c.digest(ns),
        'schema_sha256': c.digest(schema), 'accounts_sha256': c.digest(base['accounts']),
        'old_migrations_sha256': c.digest(old), 'new_migration_count': len(new),
        'storage_bucket_count': base['storage_bucket_count'], 'aliases_match': snapshot['aliases_match'] is True,
        'media_absent': snapshot['media_absent'] is True, 'observed_at': metadata['observed_at']}


def invariant(raw):
    value = {k: raw[k] for k in ('role_graph', 'roles', 'default_acl', 'api_overrides', 'views', 'triggers', 'event_triggers')}
    value['functions'] = [f for f in raw['functions'] if f['schema'] not in ('noura_media_api', 'noura_media_private')]
    value['policies'] = [p for p in raw['policies'] if p['name'] not in ('noura_media_objects_deny_v01', 'noura_media_bucket_deny_v01')]
    value['buckets'] = [b for b in raw['buckets'] if b['id'] != 'progress-private']
    value['objects'] = {k: v for k, v in raw['object_counts'].items() if k != 'progress-private'}
    return c.digest(value)


def audit(raw, *, root=c.ROOT):
    value = row(raw); c.need(value['kind'] == 'D2_READONLY_MEDIA_STATE_V01')
    wrapped = value['d1']; c.preflight.observer(wrapped['observer'])
    data = wrapped['audit']['d1_audit']; defs = data['d1']; media = defs['media']
    blueprint = json.loads((root/c.BLUEPRINT).read_text(encoding='utf-8'))
    plan = c.package.check(root); expected = source_functions(root)
    functions = {f['schema']+'.'+f['name']: f for f in media['functions']}
    function_metadata = {f['signature'].split('(')[0]: f for f in data['functions']
                         if f['schema'] in ('noura_media_api', 'noura_media_private')}
    exact_functions = len(media['functions']) == len(functions) == len(function_metadata) == 27 and set(functions) == set(expected)
    if exact_functions:
        for name, wanted in expected.items():
            f, meta = functions[name], function_metadata.get(name, {})
            schema, simple = name.split('.')
            rights = {'postgres': 'X'}
            if (schema == 'noura_media_api' and simple != 'claim_progress_photo_upload') or simple in PRIVATE_SERVICE:
                rights['service_role'] = 'X'
            exact_functions = exact_functions and f['owner'] == meta.get('owner') == 'postgres'
            exact_functions = exact_functions and acl(f['acl'], rights) and acl(meta.get('acl'), rights)
            exact_functions = exact_functions and header(f['definition']) == wanted['header']
            exact_functions = exact_functions and meta.get('definer') is wanted['definer'] and meta.get('language') == wanted['language']
            exact_functions = exact_functions and meta.get('clients') in (None, [])
    tables = [r for r in media['relations'] if r['kind'] == 'r']
    table_access = len(tables) == 7 and {t['name'] for t in tables} == TABLES and all(
        t['owner'] == 'postgres' and t['rls'] is True and t['force'] is False and acl(t['acl'], {'postgres': 'arwdDxt'}) for t in tables)
    schemas = len(media['schemas']) == 2 and {s['name'] for s in media['schemas']} == {'noura_media_api', 'noura_media_private'} and all(
        s['owner'] == 'postgres' and acl(s['acl'], {'postgres': 'UC', 'service_role': 'U'}) for s in media['schemas'])
    prior_relations = {x['name']: x for x in blueprint['media_catalog']['relations']}
    actual = {x['name']: x for x in media['relations']}
    prior_exact = all(n in actual and definition_fp([actual[n]]) == definition_fp([v]) for n, v in prior_relations.items())
    columns_exact = all(name in actual and actual[name]['columns'] == columns
        and all(type(column['notnull']) is bool for column in actual[name]['columns'])
        for name, columns in new_columns(root).items())
    target = [b for b in data['buckets'] if b.get('id') == 'progress-private' or b.get('name') == 'progress-private']
    bucket_ok = len(target) == 1 and all(type(target[0].get(k)) is type(v) and target[0].get(k) == v for k, v in plan['bucket_create']['body'].items())
    bucket_ok = bucket_ok and target[0].get('lifecycle_configuration', 'MISSING') is None
    objects = data['object_counts']; bucket_ok = bucket_ok and all(type(v) is int and v >= 0 for v in objects.values()) and objects.get('progress-private', 0) == 0
    counts = {k: data[k] for k in ('runtime_rows', 'enabled_rows', 'build_rows', 'artifact_rows', 'grant_rows')}
    counts.update({k: value[k] for k in ('upload_job_rows', 'writer_fence_rows', 'erasure_job_rows')})
    empty = value['count_visibility_verified'] is True and counts == {'runtime_rows': 1, 'enabled_rows': 0, 'build_rows': 0, 'artifact_rows': 0, 'grant_rows': 0, 'upload_job_rows': 0, 'writer_fence_rows': 0, 'erasure_job_rows': 0} and all(type(v) is int for v in counts.values())
    return {'kind': 'D2_AUDIT_FILTERED_V01', 'catalog_sha256': c.digest(defs), 'invariant_sha256': invariant(data),
        'deny_exact': definition_fp(defs['deny']) == blueprint['deny_catalog_sha256'],
        'function_bodies_exact': type(value['function_count']) is int and value['function_count'] == 27 and value['function_body_sha256_lf'] == plan['expected_function_body_sha256_lf'],
        'function_metadata_exact': bool(exact_functions), 'schemas_acl_exact': bool(schemas), 'tables_rls_acl_exact': bool(table_access),
        'original_relations_exact': prior_exact, 'new_columns_exact': columns_exact, 'empty_disabled_visible': empty, 'private_empty_bucket_exact': bool(bucket_ok),
        'storage_rls': defs['storage_rls'] is True, 'client_role_graph_safe': defs['client_role_graph_safe'] is True,
        'api_relations_empty': data['api_relations'] == [], 'observed_at': data['observed_at']}


def assess(projections, records, binding, signoff=None):
    """Never interprets a tool success as deployment acceptance. No I/O."""
    result = {'status': 'UNVERIFIED', 'infrastructure_verified_disabled': False,
              'runtime_gate': False, 'Android_accepted': False, 'missing_or_failed': []}
    try:
        c.need(set(projections) == {'NAMESPACE_PRE', 'NAMESPACE_POST', 'AUDIT_PRE', 'AUDIT_POST'})
        c.need(all(s in records for s in c.SLOTS))
        pre, post = projections['NAMESPACE_PRE'], projections['NAMESPACE_POST']
        a, b = projections['AUDIT_PRE'], projections['AUDIT_POST']
        tests = {'namespace_34': pre['namespace_sha256'] == post['namespace_sha256'] == c.package.check()['historical_namespace']['stable_sha256'],
                 'aliases': pre['aliases_match'] and post['aliases_match'],
                 'schema_accounts_history_unchanged': all(pre[k] == post[k] for k in ('schema_sha256', 'accounts_sha256', 'old_migrations_sha256')),
                 'one_new_migration': pre['new_migration_count'] == 0 and post['new_migration_count'] == 1,
                 'only_bucket_added': type(pre['storage_bucket_count']) is int and pre['storage_bucket_count'] == 0 and type(post['storage_bucket_count']) is int and post['storage_bucket_count'] == 1,
                 'media_delta': pre['media_absent'] is True and post['media_absent'] is False,
                 'non_media_invariant': a['invariant_sha256'] == b['invariant_sha256'],
                 'ordered_observations': c.stamp(b['observed_at']) >= c.stamp(a['observed_at']) and c.stamp(post['observed_at']) >= c.stamp(pre['observed_at'])}
        tests.update({k: b[k] is True for k in ('deny_exact', 'function_bodies_exact', 'function_metadata_exact', 'schemas_acl_exact', 'tables_rls_acl_exact', 'original_relations_exact', 'new_columns_exact', 'empty_disabled_visible', 'private_empty_bucket_exact', 'storage_rls', 'client_role_graph_safe', 'api_relations_empty')})
        tests['project_pre_post'] = all(records[s]['verified_precondition'] is True or records[s]['status'] == 'OBSERVED' for s in ('PROJECT_PRE', 'PROJECT_POST'))
        tests['preflight_verified'] = all(records[s]['verified_precondition'] is True for s in c.SLOTS[:6])
        tests['project_exact'] = all(records[s]['summary'] == c.preflight.PROJECT for s in ('PROJECT_PRE', 'PROJECT_POST'))
        tests['apply_ack'] = records['APPLY_BUNDLE']['status'] == 'CALL_COMPLETED_NOT_ACCEPTED'
        tests['bucket_create_post'] = all(records[s]['status'] == 'OBSERVED' for s in ('BUCKET_CREATE', 'BUCKET_POST'))
        for kind in ('REST_CONFIG', 'STORAGE_CONFIG'):
            observations = [records[kind+'_'+part]['summary'] for part in ('PRE', 'POST')]
            before, after = [x['existing_observation']['summary'] for x in observations]
            tests[kind+'_parity'] = type(before) is dict and before == after and observations[1].get('full_config_unchanged_in_RAM') is True
            tests[kind+'_safe_projection'] = all(x.get('safe_config_projection') == 'SELECTED_NON_SECRET_FIELDS_V01' for x in observations)
            tests[kind+'_observed'] = all(records[kind+'_'+part]['status'] == 'OBSERVED' for part in ('PRE', 'POST'))
        result['checks'] = tests
        result['missing_or_failed'] = [k for k, v in tests.items() if v is not True]
        if result['missing_or_failed']: return result
        expected = {**binding, 'post_catalog_sha256': b['catalog_sha256'], **{k: True for k in MANUAL}}
        if type(signoff) is not dict or signoff != expected or any(signoff[k] is not True for k in MANUAL):
            result['status'] = 'PENDING_MANUAL_TABLE_CATALOG_REVIEW'; result['missing_or_failed'] = list(MANUAL); return result
        result.update(status='D2_INFRASTRUCTURE_VERIFIED_DISABLED', infrastructure_verified_disabled=True)
        return result
    except Exception:
        result['missing_or_failed'] = ['MISSING_OR_UNINTERPRETABLE_EVIDENCE']
        return result
