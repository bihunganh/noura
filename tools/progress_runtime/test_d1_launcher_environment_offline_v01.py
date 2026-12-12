from copy import deepcopy
import json
import os
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
import uuid
from unittest.mock import patch

import d1_launcher_environment_offline_v01 as env


def synthetic():
    return {'SystemDrive':'C:','SystemRoot':r'C:\Windows','WINDIR':r'C:\Windows',
        'TEMP':r'C:\Users\Synthetic User\AppData\Local\Temp','TMP':r'C:\Users\Synthetic User\AppData\Local\Temp',
        'LOCALAPPDATA':r'C:\Users\Synthetic User\AppData\Local','APPDATA':r'C:\Users\Synthetic User\AppData\Roaming',
        'USERPROFILE':r'C:\Users\Synthetic User','ProgramData':r'C:\ProgramData',
        'HOMEDRIVE':'D:','HOMEPATH':r'\DifferentHome','PATH':r'C:\Windows\System32','PSModulePath':r'C:\Windows\System32\WindowsPowerShell\v1.0\Modules'}


class Tests(unittest.TestCase):
    def test_actual_environment_filter_preserves_SystemDrive_ProgramData_and_home(self):
        source=synthetic();before=deepcopy(source);value=env.safe_environment(source)
        self.assertEqual(source,before);self.assertEqual(value['SystemDrive'],'C:')
        self.assertEqual(value['ProgramData'],r'C:\ProgramData');self.assertEqual(value['HOMEDRIVE'],'D:')
        self.assertEqual(value['PYTHONIOENCODING'],'utf-8')

    def test_windows_case_insensitive_mapping_and_missing_drive_derivation(self):
        source={k.lower():v for k,v in synthetic().items()};source.pop('systemdrive')
        value=env.safe_environment(source);self.assertEqual(value['SystemDrive'],'C:')
        self.assertIn('SystemRoot',value);self.assertIn('ProgramData',value)

    def test_conflicting_casing_root_drive_and_unexpanded_required_paths_rejected(self):
        for edit in ({'SYSTEMDRIVE':'D:'},{'SystemDrive':'D:'},{'SystemRoot':'relative'},
                     {'WINDIR':r'D:\Windows'},{'ProgramData':'%SystemDrive%\\ProgramData'},
                     {'TEMP':'C:\\Temp\nBAD'},{'SystemDrive':'C:\\'},{'SystemDrive':'\\server'}):
            with self.subTest(edit=edit),self.assertRaises(env.Rejected):env.safe_environment({**synthetic(),**edit})

    def test_missing_roots_or_programdata_fail_before_any_spawn(self):
        for key in ('SystemRoot','ProgramData','TEMP','LOCALAPPDATA'):
            source=synthetic();source.pop(key)
            with patch.object(env.subprocess,'run',side_effect=AssertionError('SPAWN')) as run:
                with self.assertRaises(env.Rejected):env.safe_environment(source)
            run.assert_not_called()

    def test_credential_proxy_python_injection_flags_are_not_forwarded(self):
        source={**synthetic(),**dict.fromkeys(['SUPABASE_SECRET','NOURA_KEY','OTHER_TOKEN',
            'HTTP_PROXY','HTTPS_PROXY','PYTHONPATH','PYTHONSTARTUP','PYTHONINSPECT','GIT_CONFIG_COUNT',
            'PSExecutionPolicyPreference'],'SYNTHETIC_PRIVATE_CANARY')}
        value=env.safe_environment(source);self.assertNotIn('SYNTHETIC_PRIVATE_CANARY',json.dumps(value))
        source['PSModulePath']='SYNTHETIC_PRIVATE_CANARY'
        self.assertEqual(env.safe_environment(source)['PSModulePath'],r'C:\Windows\System32\WindowsPowerShell\v1.0\Modules')

    def test_original_frozen_filter_still_exhibits_omission_not_silently_patched(self):
        import d1_launcher_v06 as old
        with patch.object(old,'os',SimpleNamespace(environ=synthetic())):
            prior=old.safe_environment()
        self.assertNotIn('SystemDrive',prior)
        self.assertIn('SystemDrive',env.safe_environment(synthetic()))

    def test_process_executable_is_derived_from_systemroot_and_probe_root_is_temp_only(self):
        value=env.safe_environment(synthetic())
        self.assertEqual(str(env.powershell(value)).replace('\\','/'),'C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe')
        with self.assertRaises(env.Rejected):env.synthetic_directory(Path(__file__).resolve().parents[2])
        with tempfile.TemporaryDirectory(prefix='wrong-prefix-') as path:
            with self.assertRaises(env.Rejected):env.synthetic_directory(path)

    @unittest.skipUnless(os.name=='nt','Windows native process probe only')
    def test_native_two_hop_hidden_probe_and_missing_drive_fallback(self):
        # Real processes, but no visible console, reader, provider, tokens or keys.
        evidence=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/20261209-m3-d1-integration-offline-v01'
        for missing in (False,True):
            source={k:v for k,v in os.environ.items() if not (missing and k.upper()=='SYSTEMDRIVE')}
            with tempfile.TemporaryDirectory(prefix=env.PREFIX) as directory:
                result=env.probe(directory,source=source)
                self.assertEqual(result['owned_child_exit'],0);self.assertFalse(result['key_input'])
                self.assertNotEqual(result['outer']['pid'],result['child']['pid'])
                with self.assertRaises(FileExistsError):env.probe(directory,source=source)
                self.assertFalse((Path(directory)/'%SystemDrive%').exists())
                with (evidence/(('windows-probe-derived-' if missing else 'windows-probe-explicit-')+uuid.uuid4().hex+'.json')).open('x',encoding='utf-8') as output:
                    json.dump(result,output,ensure_ascii=False,indent=2)

    @unittest.skipUnless(os.name=='nt','PowerShell AST parser only')
    def test_powershell_wrapper_AST_parses_without_input_or_provider_commands(self):
        executable=env.powershell(env.safe_environment())
        script="$nouraErrors=$null; $nouraTokens=$null; [System.Management.Automation.Language.Parser]::ParseFile($args[0],[ref]$nouraTokens,[ref]$nouraErrors) > $null; if($nouraErrors.Count -ne 0){exit 2}; 'AST_OK'"
        # -Command treats args differently; fixed literal path escaped as data.
        script=script.replace('$args[0]',"'"+str(env.WRAPPER).replace("'","''")+"'")
        result=subprocess.run([str(executable),'-NoLogo','-NoProfile','-NonInteractive','-Command',script],
            env=env.safe_environment(),stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NO_WINDOW,timeout=20)
        self.assertEqual(result.returncode,0);self.assertIn(b'AST_OK',result.stdout)
        text=env.WRAPPER.read_text(encoding='utf-8')
        self.assertIn('-WindowStyle Hidden',text);self.assertNotIn('Read-Host ',text)
        self.assertNotIn('--secret-worker',text);self.assertNotIn('d1_deployment_v06',text)


if __name__=='__main__':unittest.main()
