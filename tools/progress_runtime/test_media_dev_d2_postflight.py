from copy import deepcopy
from datetime import datetime, timezone, timedelta
import json
import re
import unittest

import media_dev_d2_postflight as p
import d1_readonly_test_fixtures_v01 as f


def audit_fixture(post=False):
    old, blue = f.audit()
    value = {'kind': 'D2_READONLY_MEDIA_STATE_V01', 'd1': old, 'count_visibility_verified': post,
        'function_count': 0, 'function_body_sha256_lf': {}, 'upload_job_rows': None,
        'writer_fence_rows': None, 'erasure_job_rows': None}
    if not post: return value
    data = old['audit']['d1_audit']; data['observed_at'] = (datetime.now(timezone.utc)+timedelta(seconds=1)).isoformat()
    data['d1']['deny'] = deepcopy(blue['deny_catalog'])
    media = data['d1']['media']; media['schemas'] = deepcopy(blue['media_catalog']['schemas'])
    media['relations'] = deepcopy(blue['media_catalog']['relations'])
    for name, columns in p.new_columns().items():
        media['relations'].append({'name': name, 'kind': 'r', 'owner': 'postgres', 'rls': True, 'force': False,
            'acl': '{postgres=arwdDxt/postgres}', 'columns': columns, 'constraints': ['SYNTHETIC_MANUAL_REVIEW_VECTOR'], 'index': None})
    media['functions'] = []
    expected = p.source_functions()
    for name, source_hash in p.c.package.FILES.items():
        text = p.c.package.checked(p.c.ROOT, name, source_hash)
        for match in re.finditer(r'CREATE FUNCTION\s+(\w+\.\w+)\(([\s\S]*?)\)\s*RETURNS[\s\S]*?\bAS\s+(\$\w*\$)[\s\S]*?\3', text):
            qname = match[1]; schema, simple = qname.split('.')
            rights = 'postgres=X/postgres'
            if (schema == 'noura_media_api' and simple != 'claim_progress_photo_upload') or simple in p.PRIVATE_SERVICE: rights += ',service_role=X/postgres'
            acl = '{'+rights+'}'
            media['functions'].append({'schema': schema, 'name': simple, 'args': match[2], 'owner': 'postgres', 'acl': acl, 'definition': match[0]+';'})
            data['functions'].append({'schema': schema, 'signature': qname+'()', 'owner': 'postgres', 'acl': acl,
                'definer': expected[qname]['definer'], 'language': expected[qname]['language'], 'config': [], 'clients': [], 'definition': match[0]+';'})
    plan = p.c.package.check(); value['function_count'] = 27; value['function_body_sha256_lf'] = plan['expected_function_body_sha256_lf']
    value.update(upload_job_rows=0, writer_fence_rows=0, erasure_job_rows=0)
    data.update(runtime_rows=1, enabled_rows=0, build_rows=0, artifact_rows=0, grant_rows=0)
    data['buckets'] = [{**plan['bucket_create']['body'], 'lifecycle_configuration': None}]
    data['policies'] += deepcopy(blue['deny_catalog'])
    return value


def namespace_fixture(post=False):
    value = f.namespace(); db = value['snapshot']['sdk_read_metadata']
    if post:
        value['snapshot']['media_absent'] = False
        db['base']['storage_bucket_count'] = 1
        db['base']['migrations'].append({'name': p.c.package.check()['migration']['name'], 'version': '20261210123456'})
        db['observed_at'] = (datetime.now(timezone.utc)+timedelta(seconds=1)).isoformat()
    return value


def vectors():
    projections = {'NAMESPACE_PRE': p.namespace(namespace_fixture()), 'NAMESPACE_POST': p.namespace(namespace_fixture(True)),
                   'AUDIT_PRE': p.audit(audit_fixture()), 'AUDIT_POST': p.audit(audit_fixture(True))}
    records = {s: {'status': 'OBSERVED', 'verified_precondition': s.endswith('_PRE'), 'summary': {}} for s in p.c.SLOTS}
    for s in ('PROJECT_PRE', 'PROJECT_POST'): records[s]['summary'] = dict(p.c.preflight.PROJECT)
    records['APPLY_BUNDLE']['status'] = 'CALL_COMPLETED_NOT_ACCEPTED'
    for kind in ('REST_CONFIG', 'STORAGE_CONFIG'):
        for phase in ('PRE', 'POST'):
            records[kind+'_'+phase]['summary'] = {'existing_observation': {'summary': {'status': 200, 'config_sha256': 'a'*64}},
                'safe_config_projection': 'SELECTED_NON_SECRET_FIELDS_V01', 'full_config_unchanged_in_RAM': True if phase == 'POST' else None}
    binding = {'run_id': 'SYNTHETIC_ONLY', 'claim_sha256': 'a'*64, 'operating_packet_sha256': 'b'*64}
    signoff = {**binding, 'post_catalog_sha256': projections['AUDIT_POST']['catalog_sha256'], **{k: True for k in p.MANUAL}}
    return projections, records, binding, signoff


class PostflightTests(unittest.TestCase):
    def test_historical_pg_function_headers_match_original_nine(self):
        blue = json.loads((p.c.ROOT/p.c.BLUEPRINT).read_text(encoding='utf-8')); expected = p.source_functions()
        for function in blue['media_catalog']['functions']:
            self.assertEqual(p.header(function['definition']), expected[function['schema']+'.'+function['name']]['header'])

    def test_header_normalization_cannot_erase_quoted_search_path(self):
        base = "CREATE FUNCTION x() RETURNS void LANGUAGE sql VOLATILE SECURITY INVOKER SET search_path='' AS $f$"
        self.assertNotEqual(p.header(base), p.header(base.replace("search_path=''", "search_path='VOLATILE'")))

    def test_positive_facts_require_explicit_bound_manual_catalog_review(self):
        projections, records, binding, signoff = vectors()
        result = p.assess(projections, records, binding)
        self.assertEqual(result['status'], 'PENDING_MANUAL_TABLE_CATALOG_REVIEW', result)
        result = p.assess(projections, records, binding, signoff)
        self.assertTrue(result['infrastructure_verified_disabled'], result)
        self.assertFalse(result['runtime_gate']); self.assertFalse(result['Android_accepted'])

    def test_wrong_claim_catalog_or_missing_checkbox_never_promotes(self):
        projections, records, binding, signoff = vectors()
        for changes in [{'claim_sha256': 'c'*64}, {'post_catalog_sha256': 'd'*64}, {p.MANUAL[0]: 1}, {p.MANUAL[1]: False}]:
            with self.subTest(changes=changes): self.assertFalse(p.assess(projections, records, binding, {**signoff, **changes})['infrastructure_verified_disabled'])

    def test_every_required_automatic_fact_cannot_be_overridden_by_signoff(self):
        original, records, binding, signoff = vectors()
        for key, value in original['AUDIT_POST'].items():
            if type(value) is bool:
                projections = deepcopy(original); projections['AUDIT_POST'][key] = False
                with self.subTest(key=key): self.assertFalse(p.assess(projections, records, binding, signoff)['infrastructure_verified_disabled'])

    def test_missing_null_masked_or_boolean_counts_never_prove_empty(self):
        for key, value in [('count_visibility_verified', False), ('writer_fence_rows', None), ('upload_job_rows', False), ('function_count', True)]:
            raw = audit_fixture(True); raw[key] = value; out = p.audit(raw)
            with self.subTest(key=key): self.assertFalse(out['empty_disabled_visible'] if key != 'function_count' else out['function_bodies_exact'])

    def test_changed_function_acl_body_header_and_table_columns_reject(self):
        for edit, check in [(lambda x: x['d1']['audit']['d1_audit']['d1']['media']['functions'][0].update(acl='{postgres=X/postgres,anon=X/postgres}'), 'function_metadata_exact'),
                            (lambda x: x['function_body_sha256_lf'].update({'unexpected': 'f'*64}), 'function_bodies_exact'),
                            (lambda x: x['d1']['audit']['d1_audit']['d1']['media']['relations'][-1]['columns'].pop(), 'new_columns_exact')]:
            raw = audit_fixture(True); edit(raw); self.assertFalse(p.audit(raw)[check])

    def test_public_versioned_nonempty_or_missing_lifecycle_bucket_reject(self):
        for change in [{'public': True}, {'versioning_status': 'ENABLED'}, {'type': 'ANALYTICS'}, {'lifecycle_configuration': {}}]:
            raw = audit_fixture(True); raw['d1']['audit']['d1_audit']['buckets'][0].update(change)
            self.assertFalse(p.audit(raw)['private_empty_bucket_exact'])
        raw = audit_fixture(True); raw['d1']['audit']['d1_audit']['object_counts']['progress-private'] = 1
        self.assertFalse(p.audit(raw)['private_empty_bucket_exact'])

    def test_namespace_row_or_history_or_unrelated_catalog_drift_blocks(self):
        for kind, key in [('NAMESPACE_POST', 'namespace_sha256'), ('NAMESPACE_POST', 'old_migrations_sha256'), ('AUDIT_POST', 'invariant_sha256')]:
            projections, records, binding, signoff = vectors(); projections[kind][key] = 'f'*64
            self.assertFalse(p.assess(projections, records, binding, signoff)['infrastructure_verified_disabled'])

    def test_old_full_config_hash_or_unknown_parity_is_not_accepted(self):
        for key, value in [('safe_config_projection', None), ('full_config_unchanged_in_RAM', None), ('full_config_unchanged_in_RAM', False)]:
            projections, records, binding, signoff = vectors(); records['REST_CONFIG_POST']['summary'][key] = value
            self.assertFalse(p.assess(projections, records, binding, signoff)['infrastructure_verified_disabled'])

    def test_missing_slot_unknown_apply_and_project_error_do_not_pass(self):
        for slot in ['PROJECT_POST', 'AUDIT_POST', 'APPLY_BUNDLE']:
            projections, records, binding, signoff = vectors(); records.pop(slot)
            self.assertFalse(p.assess(projections, records, binding, signoff)['infrastructure_verified_disabled'])


if __name__ == '__main__': unittest.main(verbosity=2)
