import os
import subprocess
import unittest
from types import SimpleNamespace
from unittest.mock import Mock,patch

from test_d1_v07_retry1_operating import Fixture,REAL_CHECK,d,bridge,launcher


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.p=REAL_CHECK()
    def setUp(self):self.f=Fixture(self.p)
    def tearDown(self):self.f.close()

    def test_environment_fix_keeps_drive_and_filters_injection(self):
        from d1_launcher_environment_offline_v01 import safe_environment
        self.assertEqual(launcher.safe_environment(),safe_environment())
        self.assertIn('SystemDrive',launcher.safe_environment());self.assertIn('ProgramData',launcher.safe_environment())
        self.assertNotIn('SUPABASE_TOKEN',launcher.safe_environment())

    def test_no_owner_grant_cannot_launch_process(self):
        self.f.auth.unlink()
        spawn=Mock(side_effect=AssertionError('SPAWN'))
        with patch.object(launcher,'subprocess',SimpleNamespace(run=spawn,PIPE=subprocess.PIPE,DEVNULL=subprocess.DEVNULL)):
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
        spawn.assert_not_called()

    def test_mocked_launch_metadata_only_and_one_shot(self):
        bridge.prepare(self.f.p)
        def helper(command,**kwargs):
            self.assertEqual(command[-1],'-LaunchConsole');self.assertIn('SystemDrive',kwargs['env'])
            self.assertNotIn('--secret-worker',command)
            launcher.claim_spawn(self.f.p)
            return Mock(returncode=0,stdout=d.canonical({'console_pid':os.getpid(),
                'started_at':d.now().isoformat(),'start_ticks':launcher.process_start_ticks(os.getpid()),
                'executable':self.p['console_host_executable']}))
        spawn=Mock(side_effect=helper)
        with patch.object(launcher,'subprocess',SimpleNamespace(run=spawn,PIPE=subprocess.PIPE,DEVNULL=subprocess.DEVNULL)):
            self.assertEqual(launcher.open_console(self.f.p)['status'],'CONSOLE_OPENED_INPUT_ONLY')
            with self.assertRaises(Exception):launcher.open_console(self.f.p)
        self.assertEqual(spawn.call_count,1)
        launcher.require_console_parent(bridge.Context(self.f.p),os.getpid())

    def test_wrong_instance_ticks_or_parent_rejected_before_reader(self):
        self.f.prepare();path=self.f.input/'console-launched.json';packet=d.read(path)
        body=bridge.verify(packet,self.f.context.controller_seal)
        for change in ({'start_ticks':str(int(body['start_ticks'])+1)},{'console_pid':os.getpid()+1},
                       {'raw_output_captured':True},{'wrapper_sha256':'0'*64}):
            path.write_bytes(d.canonical(bridge.signed({**body,**change},self.f.context.controller_seal)))
            with self.assertRaises(Exception):launcher.require_console_parent(self.f.context,os.getpid())

    def test_powershell_AST_and_exact_tick_comparison_no_key_input(self):
        source=str(launcher.WRAPPER).replace("'","''")
        script="$nouraErr=$null;$nouraTokens=$null;[System.Management.Automation.Language.Parser]::ParseFile('"+source+"',[ref]$nouraTokens,[ref]$nouraErr)>$null;if($nouraErr.Count){exit 2};[Console]::WriteLine((Get-Process -Id "+str(os.getpid())+").StartTime.ToUniversalTime().Ticks.ToString())"
        result=subprocess.run([self.p['console_host_executable'],'-NoLogo','-NoProfile','-NonInteractive','-Command',script],
            env=launcher.safe_environment(),stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NO_WINDOW,timeout=20)
        self.assertEqual(result.returncode,0);self.assertEqual(result.stdout.decode().strip(),launcher.process_start_ticks(os.getpid()))


if __name__=='__main__':unittest.main()
