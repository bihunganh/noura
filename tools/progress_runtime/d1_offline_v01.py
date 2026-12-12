"""D1 controller and real HTTP loopback adapters. No DEV/live/credential entry.

Admin bridge is synthetic and loopback-only; it is NOT a hosted admin receipt
authority. Future live adapters require a new source revision and owner start.
"""
from dataclasses import dataclass
import argparse
import hashlib
import http.client
import ipaddress
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib.parse import urlsplit
import uuid

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = 'docs/m3/PROGRESS_M3_DEV_RPC_STORAGE_MANIFEST_20261207.json'
MANIFEST_SHA = '913760d26517576f98b82555588163fef960dfbabed3a54af7ffdb089ab5ee3e'
PACKAGE = 'docs/m3/PROGRESS_M3_D1_OFFLINE_PACKAGE_20261207.json'
PROJECT = 'wuhxwgbhioooibquvbrt'
NAMESPACE = 'bf80b04fe5af69f46665b8b42e3c005b032198cf0c05be54f30a2d3bc87beea6'
SLOTS = ('PRE_PROJECT', 'PRE_CATALOG', 'PRE_BUCKET', 'APPLY_DENY',
         'VERIFY_DENY', 'APPLY_RPC', 'VERIFY_RPC', 'CREATE_BUCKET',
         'VERIFY_BUCKET', 'POST_CATALOG', 'POST_BUCKET', 'POST_PROJECT')
BUCKET = {'id': 'progress-private', 'name': 'progress-private', 'type': 'STANDARD',
          'public': False, 'file_size_limit': 5242880,
          'allowed_mime_types': ['image/jpeg'], 'versioning_status': 'DISABLED'}
SYNTHETIC_KEY = 'sb_secret_FAKE_b68cf3'
REQUIRED_SOURCES = {
    'tools/progress_runtime/d1_offline_v01.py',
    'tools/progress_runtime/test_d1_offline_v01.py',
    'tools/progress_runtime/test_d1_postgres_v01.py',
    'supabase/proposals/progress_media_d1_catalog_v01.sql',
    'docs/m3/PROGRESS_M3_PHOTO_D1_OWNER_APPROVAL_20261207.txt',
    'docs/m3/PROGRESS_M3_D1_OFFLINE_RUNNER_CONTRACT_20261207.txt',
    'supabase/proposals/progress_media_storage_deny_v01.sql',
    'supabase/proposals/progress_media_grants_v01.sql',
}


class Stop(Exception):
    def __init__(self): super().__init__('D1_OFFLINE_STOP_REDACTED')


def need(value):
    if not value: raise Stop()


def digest(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'),
                      ensure_ascii=True, allow_nan=False).encode('ascii')


def strict_json(raw):
    def pairs(items):
        result = {}
        for k, v in items:
            need(k not in result)
            result[k] = v
        return result
    def invalid(_): raise Stop()
    try:
        return json.loads(raw.decode('utf-8'), object_pairs_hook=pairs,
                          parse_constant=invalid)
    except Exception: raise Stop() from None


def file_json(path): return strict_json(Path(path).read_bytes())


@dataclass(frozen=True)
class Recipe:
    """Only synthetic baseline oracles accepted in this offline revision."""
    old_schema: str
    other_storage: str
    old_migrations: str
    deny_catalog: str
    media_catalog: str
    max_age_seconds: int = 30
    mode: str = 'SYNTHETIC_LOOPBACK_ONLY'
    exposed_schemas: tuple = ('public', 'noura_progress_api')

    def validate(self):
        need(self.mode == 'SYNTHETIC_LOOPBACK_ONLY')
        need(type(self.max_age_seconds) is int and 1 <= self.max_age_seconds <= 30)
        need(type(self.exposed_schemas) is tuple and
             all(type(x) is str and x not in ('*', 'noura_media_api', 'noura_media_private')
                 for x in self.exposed_schemas))
        for value in (self.old_schema, self.other_storage, self.old_migrations,
                      self.deny_catalog, self.media_catalog):
            need(type(value) is str and re.fullmatch('[0-9a-f]{64}', value))


class Journal:
    """Exclusive claim; flushed intents precede dispatch. Never reopens/resumes.

    fsync files and POSIX directory; Windows directory/power-loss durability is
    not established. Any I/O failure blocks further adapter requests.
    """
    def __init__(self, root, recipe):
        recipe.validate()
        self.root = Path(root)
        self.root.mkdir(exist_ok=False)
        self.bad = False
        self.seq = 0
        self.used = set()
        self.recipe_sha = hashlib.sha256(canonical(recipe.__dict__)).hexdigest()
        try:
            with (self.root/'claim.json').open('xb') as f:
                f.write(canonical({'kind': 'D1_SYNTHETIC_CLAIM',
                                   'id': str(uuid.uuid4()),
                                   'manifest_sha256': MANIFEST_SHA,
                                   'recipe_sha256': self.recipe_sha}))
                f.flush(); os.fsync(f.fileno())
            self.stream = (self.root/'events.jsonl').open('xb')
            if os.name != 'nt':
                fd = os.open(self.root, os.O_RDONLY)
                try: os.fsync(fd)
                finally: os.close(fd)
        except Exception:
            self.bad = True
            raise Stop() from None

    def event(self, slot, state):
        need(not self.bad and slot in SLOTS and state in
             ('reserved', 'dispatched', 'observed', 'verified', 'stopped'))
        try:
            self.stream.write(canonical({'seq': self.seq, 'slot': slot, 'state': state}) + b'\n')
            self.stream.flush(); os.fsync(self.stream.fileno())
            self.seq += 1
        except Exception:
            self.bad = True
            raise Stop() from None

    def intent(self, slot):
        need(slot not in self.used)
        self.used.add(slot)
        self.event(slot, 'reserved')
        self.event(slot, 'dispatched')

    def close(self):
        try: self.stream.close()
        except Exception: self.bad = True


class LoopbackHTTP:
    """No proxy/env credentials, redirects, retries, cookie jar or remote URL."""
    def __init__(self, origin):
        self.origin = origin
        self.assert_local()

    def assert_local(self):
        try:
            u = urlsplit(self.origin)
            need(u.scheme == 'http' and u.username is None and u.password is None
                 and not u.path and not u.query and not u.fragment
                 and u.port is not None and 1 <= u.port <= 65535
                 and str(ipaddress.ip_address(u.hostname)) in ('127.0.0.1', '::1'))
            return u
        except Exception: raise Stop() from None

    def request(self, method, path, body=None, storage=False):
        u = self.assert_local()  # recheck before every socket, not constructor only
        if storage:
            need((method, path) in (('GET', '/storage/v1/bucket/progress-private'),
                                   ('POST', '/storage/v1/bucket')))
            need(body is None if method == 'GET' else body == BUCKET)
        else:
            need(method == 'POST' and path in ('/offline/d1/project',
                 '/offline/d1/catalog', '/offline/d1/apply'))
        raw = None if body is None else canonical(body)
        need(raw is None or len(raw) <= 65536)
        headers = {'Content-Type': 'application/json', 'Cache-Control': 'no-store'}
        if storage: headers['apikey'] = SYNTHETIC_KEY
        connection = http.client.HTTPConnection(u.hostname, u.port, timeout=5)
        try:
            connection.request(method, path, raw, headers)
            response = connection.getresponse()
            # Never forward error bodies or headers into exceptions/journals.
            if storage and method == 'GET' and response.status == 404:
                return None
            need(response.status == 200 and
                 response.getheader('Content-Type', '').split(';')[0].strip() == 'application/json')
            data = response.read(65537)
            need(len(data) <= 65536)
            return strict_json(data)
        except Exception: raise Stop() from None
        finally: connection.close()


class AdminBridge:
    def __init__(self, http): self.http = http
    def assert_local(self): self.http.assert_local()
    def project(self): return self.http.request('POST', '/offline/d1/project', {})
    def catalog(self): return self.http.request('POST', '/offline/d1/catalog', {})
    def apply(self, index, sql, sha):
        need(index in (0, 1) and hashlib.sha256(sql.encode('utf-8')).hexdigest() == sha)
        return self.http.request('POST', '/offline/d1/apply',
                                 {'index': index, 'sql': sql, 'sha256': sha})


class StorageBridge:
    def __init__(self, http): self.http = http
    def assert_local(self): self.http.assert_local()
    def get(self):
        return self.http.request('GET', '/storage/v1/bucket/progress-private', storage=True)
    def create(self):
        return self.http.request('POST', '/storage/v1/bucket', dict(BUCKET), storage=True)


class Runner:
    def __init__(self, recipe, admin, storage, journal):
        recipe.validate()
        need(journal.recipe_sha == hashlib.sha256(canonical(recipe.__dict__)).hexdigest())
        self.recipe, self.admin, self.storage, self.journal = recipe, admin, storage, journal
        self.start = None
        self.ok = set()
        self.latest = None
        self.expected_sql = None
        self.source_checked = False

    def step(self, slot, action, verify):
        need(not self.journal.bad)
        self.admin.assert_local(); self.storage.assert_local()
        self.journal.intent(slot)
        value = action()
        self.journal.event(slot, 'observed')
        verify(value)
        self.journal.event(slot, 'verified')
        self.ok.add(slot)
        return value

    def project(self, value):
        need(value == {'id': PROJECT, 'name': 'noura-dev', 'status': 'ACTIVE_HEALTHY',
                       'mode': 'SYNTHETIC_LOOPBACK_ONLY'})

    def catalog(self, v, stage=None):
        r = self.recipe
        required = {'mode', 'project', 'namespace_sha256', 'namespace_rows',
                    'old_schema_sha256', 'other_storage_sha256', 'old_migrations_sha256',
                    'deny_catalog_sha256', 'media_catalog_sha256', 'migration_sources',
                    'runtime_enabled', 'other_media_rows', 'bucket', 'storage_rls',
                    'policy_owner_ok', 'client_bypass_absent', 'versioning_supported',
                    'exposed_schemas'}
        need(type(v) is dict and set(v) == required)
        need(v['mode'] == r.mode and v['project'] == PROJECT and
             v['namespace_sha256'] == NAMESPACE and type(v['namespace_rows']) is int and v['namespace_rows'] == 34 and
             v['old_schema_sha256'] == r.old_schema and
             v['other_storage_sha256'] == r.other_storage and
             v['old_migrations_sha256'] == r.old_migrations)
        for k in ('storage_rls', 'policy_owner_ok', 'client_bypass_absent', 'versioning_supported'):
            need(v[k] is True)
        exposed = v['exposed_schemas']
        need(type(exposed) is list and all(type(x) is str for x in exposed) and
             tuple(exposed) == r.exposed_schemas)
        d, m, b = (v['deny_catalog_sha256'] is not None,
                   v['media_catalog_sha256'] is not None, v['bucket'] is not None)
        need((d, m, b) in ((False, False, False), (True, False, False),
                           (True, True, False), (True, True, True)))
        if stage is not None: need((d, m, b) == stage)
        need(v['deny_catalog_sha256'] == (r.deny_catalog if d else None))
        need(v['media_catalog_sha256'] == (r.media_catalog if m else None))
        need(v['runtime_enabled'] is (False if m else None) and
             type(v['other_media_rows']) is int and v['other_media_rows'] == 0)
        sources = [s[1] for s in self.expected_sql]
        need(v['migration_sources'] == sources[:int(d)+int(m)])
        if b: self.bucket(v['bucket'])
        self.latest = v

    def bucket(self, value):
        need(type(value) is dict and value == {**BUCKET, 'lifecycle_configuration': None,
                                               'all_version_objects': 0})
        need(value['public'] is False and type(value['all_version_objects']) is int)

    def absent(self, value): need(value is None)

    def acknowledgement(self, value, sha): need(value == {'applied_sha256': sha})

    def run(self):
        failed = False
        postflight_ok = False
        try:
            check_package()
            need(digest(ROOT/MANIFEST) == MANIFEST_SHA)
            manifest = file_json(ROOT/MANIFEST)
            ops = manifest['proposed_future_D1']['operations'][:2]
            self.expected_sql = []
            for op in ops:
                path = (ROOT/op['artifact']).resolve()
                need(path.is_relative_to(ROOT.resolve()) and digest(path) == op['sha256'])
                # Preserve exact source bytes in adapter, not universal-newline rewriting.
                self.expected_sql.append((path.read_bytes().decode('utf-8'), op['sha256']))
            self.source_checked = True
            self.start = time.monotonic()
            self.step('PRE_PROJECT', self.admin.project, self.project)
            self.step('PRE_CATALOG', self.admin.catalog,
                      lambda v: self.catalog(v, (False, False, False)))
            self.step('PRE_BUCKET', self.storage.get, self.absent)
            for index, slot, verify_slot in ((0, 'APPLY_DENY', 'VERIFY_DENY'),
                                            (1, 'APPLY_RPC', 'VERIFY_RPC')):
                need(time.monotonic()-self.start <= self.recipe.max_age_seconds)
                check_package()
                sql, sha = self.expected_sql[index]
                self.step(slot, lambda i=index, s=sql, h=sha: self.admin.apply(i, s, h),
                          lambda v, h=sha: self.acknowledgement(v, h))
                self.step(verify_slot, self.admin.catalog,
                          lambda v, i=index: self.catalog(v, (True, i == 1, False)))
            need(time.monotonic()-self.start <= self.recipe.max_age_seconds)
            check_package()
            self.step('CREATE_BUCKET', self.storage.create,
                      lambda v: need(v == {'name': 'progress-private'}))
            self.step('VERIFY_BUCKET', self.storage.get, self.bucket)
        except Exception:
            failed = True  # No raw exception/response/body reaches output.
        # No further mutation after any failure. Three bounded read-only slots.
        # If disk cannot record intents, make no further adapter requests.
        for slot, action, verify in (
                ('POST_CATALOG', self.admin.catalog, lambda v: self.catalog(v)),
                ('POST_BUCKET', self.storage.get, self.verify_final_bucket),
                ('POST_PROJECT', self.admin.project, self.project)):
            if self.journal.bad or not self.source_checked: break
            try: self.step(slot, action, verify)
            except Exception: failed = True
        postflight_ok = all(s in self.ok for s in SLOTS[-3:])
        success = not failed and self.ok == set(SLOTS)
        result = {'kind': 'D1_SYNTHETIC_RESULT', 'status': 'PASS' if success else 'STOP',
                  'verified_slots': [s for s in SLOTS if s in self.ok],
                  'postflight_verified': postflight_ok,
                  'admin_postflight_required': not postflight_ok,
                  'journal_io_failed': self.journal.bad,
                  'live_permitted': False, 'Flutter_write_gate': False}
        self.journal.close()
        if self.journal.bad:
            result.update(status='STOP', admin_postflight_required=True, journal_io_failed=True)
        # Result durability failure cannot turn a partial run into a PASS.
        try:
            with (self.journal.root/'result.json').open('xb') as f:
                f.write(canonical(result)); f.flush(); os.fsync(f.fileno())
        except Exception:
            result.update(status='STOP', admin_postflight_required=True, journal_io_failed=True)
        return result

    def verify_final_bucket(self, value):
        need('POST_CATALOG' in self.ok and self.latest is not None)
        expected = self.latest['bucket']
        if expected is None: self.absent(value)
        else:
            self.bucket(value)
            need(value == expected)


def check_package():
    p = file_json(ROOT/PACKAGE)
    need(p['kind'] == 'NOURA_M3_D1_LOOPBACK_PACKAGE_V1' and
         p['execution_surface'] == 'SYNTHETIC_LOOPBACK_ONLY')
    for k in ('live_execution_allowed', 'credential_prompt_available',
              'Auth_DEV_Storage_allowed', 'Flutter_write_gate'):
        need(p[k] is False)
    need(p['owner_policy_and_design_approved'] is True and p['owner_live_start_approved'] is False)
    need(p['manifest_sha256'] == MANIFEST_SHA and digest(ROOT/MANIFEST) == MANIFEST_SHA)
    historical = file_json(ROOT/MANIFEST)
    for rel, sha in {**historical['source_sha256'],
                     **historical['repo']['old_pin_files_sha256']}.items():
        path = (ROOT/rel).resolve()
        need(path.is_relative_to(ROOT.resolve()) and digest(path) == sha)
    need(p['slots'] == list(SLOTS) and p['max_mutation_dispatches'] == 3)
    need(set(p['source_sha256']) == REQUIRED_SOURCES)
    for rel, sha in p['source_sha256'].items():
        path = (ROOT/rel).resolve()
        need(path.is_relative_to(ROOT.resolve()) and digest(path) == sha)
    return {'status': 'OFFLINE_SOURCE_CHECK_PASS', 'live_permitted': False,
            'credential_prompt': False, 'logical_slots': 12}


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self, _): self.exit(2, 'D1_NO_LIVE_OR_CREDENTIAL_ENTRY\n')
    parser = Quiet()
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--describe', action='store_true')
    parser.parse_args(argv)
    try:
        print(json.dumps(check_package())); return 0
    except Exception:
        print('D1_OFFLINE_CHECK_STOPPED_REDACTED', file=sys.stderr); return 2


if __name__ == '__main__': raise SystemExit(main())
