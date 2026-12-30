import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen


class NativeBridgeTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.run = '11111111-1111-4111-8111-111111111111'
        (self.root / 'native-config.json').write_text(json.dumps({'NOURA_WORKOUT_RUN_ID': self.run}))
        (self.root / 'phase.txt').write_text('seed')
        env = dict(os.environ, NOURA_M2_NATIVE_DIR=str(self.root), NOURA_M2_NATIVE_PORT='0',
                   NOURA_M2_A_EMAIL='synthetic@example.invalid', NOURA_M2_A_PASSWORD='synthetic-secret')
        self.process = subprocess.Popen([sys.executable, str(Path(__file__).with_name('native_bridge.py'))],
                                        env=env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.port = int(self.process.stdout.readline().strip())

    def tearDown(self):
        self.process.terminate()
        self.process.wait(timeout=5)
        self.process.stdout.close()
        self.temp.cleanup()

    def call(self, path, body=None):
        request = Request(f'http://127.0.0.1:{self.port}/{path}',
                          data=None if body is None else json.dumps(body).encode())
        try:
            with urlopen(request, timeout=3) as response:
                return response.status, json.load(response)
        except HTTPError as error:
            with error:
                return error.code, json.load(error)

    def test_nested_credentials_are_rejected_without_journaling(self):
        for key in ['password', 'access_token', 'Authorization', 'confirmation_proof']:
            self.assertEqual(self.call(f'{self.run}/journal', {'nested': [{key: 'synthetic'}]})[0], 400)
        self.assertFalse((self.root / 'seed-journal.json').exists())

    def test_confirmation_fields_are_rejected_on_every_write_route(self):
        for route in ['start', 'journal', 'result']:
            for key in ['confirmation', 'server_confirmation', 'CoNfIrMaTiOn']:
                for value in ['synthetic', {'id': 'synthetic'}, ['synthetic', {'id': 'synthetic'}]]:
                    field = {key: value}
                    for payload in [field, {'nested': field}, {'nested': [{'child': field}]}]:
                        with self.subTest(route=route, key=key, value=value, payload=payload):
                            self.assertEqual(self.call(f'{self.run}/{route}', payload)[0], 400)
        for filename in ['seed-started.json', 'seed-journal.json', 'seed-result.json']:
            self.assertFalse((self.root / filename).exists())

    def test_confirmation_rejection_preserves_existing_evidence_bytes(self):
        for route, filename in [('start', 'seed-started.json'), ('journal', 'seed-journal.json'),
                                ('result', 'seed-result.json')]:
            self.assertEqual(self.call(f'{self.run}/{route}', {'status': 'original'})[0], 200)
            before = (self.root / filename).read_bytes()
            for payload in [{'confirmation': 'synthetic'},
                            {'nested': [{'server_confirmation': {'id': 'synthetic'}}]}]:
                with self.subTest(route=route, payload=payload):
                    self.assertEqual(self.call(f'{self.run}/{route}', payload)[0], 400)
                    self.assertEqual((self.root / filename).read_bytes(), before)

    def test_safe_native_metadata_can_still_be_journaled(self):
        payload = {'run_id': self.run, 'ids': [self.run],
                   'commands': [{'key': self.run, 'session': self.run, 'owner': self.run}],
                   'checks': ['saved exact receipt'], 'pending_key': self.run,
                   'pending_expires_at': '2026-12-05T02:56:44Z',
                   'fault_injection': 'discard actual success response', 'final_version': 4}
        self.assertEqual(self.call(f'{self.run}/journal', payload)[0], 200)
        self.assertEqual(json.loads((self.root / 'seed-journal.json').read_text()), payload)

    def test_start_and_result_cannot_be_overwritten_or_replayed(self):
        for route, filename in [('start', 'seed-started.json'), ('result', 'seed-result.json')]:
            self.assertEqual(self.call(f'{self.run}/{route}', {'status': 'first'})[0], 200)
            before = (self.root / filename).read_bytes()
            self.assertEqual(self.call(f'{self.run}/{route}', {'status': 'second'})[0], 409)
            self.assertEqual((self.root / filename).read_bytes(), before)

    def test_unknown_run_cannot_retrieve_credentials(self):
        self.assertEqual(self.call('wrong/credentials/A')[0], 404)
        status, result = self.call(f'{self.run}/credentials/A')
        self.assertEqual(status, 200)
        self.assertEqual(result['password'], 'synthetic-secret')
        for file in self.root.iterdir():
            self.assertNotIn('synthetic-secret', file.read_text())

    def test_unknown_phase_cannot_write(self):
        (self.root / 'phase.txt').write_text('unapproved')
        self.assertEqual(self.call(f'{self.run}/start', {'run_id': self.run})[0], 409)
        self.assertFalse((self.root / 'unapproved-started.json').exists())
