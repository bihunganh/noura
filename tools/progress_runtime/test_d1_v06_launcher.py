import io
import json
import os
from pathlib import Path
import subprocess
import unittest
from types import SimpleNamespace
from contextlib import redirect_stdout
from unittest.mock import patch,Mock

import test_d1_v06_operating_adapter as fixtures

bridge=fixtures.bridge;d=fixtures.d;launcher=fixtures.launcher


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=fixtures.REAL_CHECK();d.baseline.reader()

    def setUp(self):
        self.extra=[patch.object(fixtures.base,'bridge',bridge),patch.object(fixtures.base,'d',d),
                    patch.object(fixtures.metadata_fixture,'d',d)]
        for item in self.extra:item.start()
        self.f=fixtures.Fixture(self.p)

    def tearDown(self):
        try:self.f.close()
        finally:
            for item in reversed(self.extra):item.stop()

    def test_default_plan_never_collects_or_launches(self):
        with patch.object(launcher,'open_console') as start,patch.object(bridge,'prepare') as prep, \
             patch.object(bridge.getpass,'getpass') as reader,redirect_stdout(io.StringIO()) as out:
            self.assertEqual(launcher.main([]),0)
        start.assert_not_called();prep.assert_not_called();reader.assert_not_called()
        self.assertEqual(json.loads(out.getvalue())['status'],'PREPARED_NOT_APPROVED_NO_KEY_INPUT')

    def test_missing_or_false_grant_blocks_launch_before_process(self):
        self.f.auth.unlink()
        with patch.object(launcher.subprocess,'run',side_effect=AssertionError('PROCESS')) as proc:
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
        proc.assert_not_called();self.assertFalse(self.f.input.exists())

    def test_spawn_claim_is_exclusive_and_bound_to_intent(self):
        self.f.prepare()
        before=d.digest(self.f.input/'console-spawn-intent.json')
        with self.assertRaises(Exception):launcher.claim_spawn(self.f.p)
        self.assertEqual(d.digest(self.f.input/'console-spawn-intent.json'),before)

    def test_missing_input_claim_never_launches(self):
        with patch.object(launcher.subprocess,'run',side_effect=AssertionError('PROCESS')) as proc:
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
        proc.assert_not_called()

    def test_launch_failure_preserves_one_shot_and_no_automatic_retry(self):
        fixtures.base.Fixture.prepare(self.f)
        with patch.object(launcher.subprocess,'run',return_value=Mock(returncode=2,stdout=b'')) as proc:
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
            self.assertTrue((self.f.input/'console-launch-intent.json').exists())
            self.assertTrue((self.f.input/'console-launch-failure.json').exists())
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
        self.assertEqual(proc.call_count,1)

    def test_only_launch_metadata_is_captured_not_private_worker_output(self):
        fixtures.base.Fixture.prepare(self.f)
        def helper(command,**kwargs):
            self.assertEqual(command[-1],'-LaunchConsole')
            self.assertNotIn('--secret-worker',command)
            launcher.claim_spawn(self.f.p)
            return Mock(returncode=0,stdout=d.canonical({'console_pid':os.getpid(),
                'started_at':d.now().isoformat(),'executable':self.p['console_host_executable']}))
        with patch.object(launcher.subprocess,'run',side_effect=helper) as proc:
            result=launcher.open_console(self.f.p)
        self.assertEqual(result['status'],'CONSOLE_OPENED_INPUT_ONLY')
        launcher.require_console_parent(self.f.context,os.getpid())
        self.assertNotIn('SUPABASE',str(proc.call_args.kwargs['env']))
        self.f.assert_private(self)

    def test_secret_environment_names_not_forwarded(self):
        # A mapping fixture avoids rewriting the real process environment (which
        # can corrupt Windows quoting of injected Git configuration variables).
        with patch.object(launcher,'os',SimpleNamespace(environ={
                'PATH':'SYNTHETIC_PATH','SUPABASE_SECRET':'SYNTHETIC_PRIVATE','OTHER_TOKEN':'SYNTHETIC_PRIVATE'})):
            env=launcher.safe_environment()
        self.assertNotIn('SUPABASE_SECRET',env);self.assertNotIn('OTHER_TOKEN',env)

    def test_worker_receipt_cannot_change_parent_or_capture_private_output(self):
        self.f.prepare();path=self.f.input/'console-launched.json'
        value=bridge.verify(d.read(path),self.f.context.controller_seal)
        for edit in [{'console_pid':os.getpid()+1},{'raw_output_captured':True},{'wrapper_sha256':'0'*64}]:
            path.write_bytes(d.canonical(bridge.signed({**value,**edit},self.f.context.controller_seal)))
            with self.assertRaises(Exception):launcher.require_console_parent(self.f.context,os.getpid())


if __name__=='__main__':unittest.main()
