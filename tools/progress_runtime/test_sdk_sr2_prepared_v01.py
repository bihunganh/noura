import copy,unittest
from unittest.mock import patch
import sdk_sr2_prepared_v01 as p

class PreparedSdkTests(unittest.TestCase):
    def test_actual_package_is_offline_source_check(self):
        v=p.check();self.assertEqual(v['SDK_requests'],18);self.assertEqual(v['total_slots'],22);self.assertFalse(v['live_permitted'])
    def test_live_or_credentials_switch_denied_before_source_or_input(self):
        for args in [['--live'],['--activate'],['--credentials'],['--auth']]:
            with patch.object(p,'check') as check:
                with self.assertRaises(SystemExit) as cm:p.main(args)
                self.assertEqual(cm.exception.code,2);check.assert_not_called()
    def test_no_toggle_can_activate_prepared_manifest(self):
        baseline=p.frozen.read(p.MANIFEST);real=p.frozen.read
        for key in ['live_execution_allowed','credential_prompt_available','Auth_DEV_Storage_device_allowed','Flutter_write_gate']:
            value=copy.deepcopy(baseline);value[key]=True
            with patch.object(p.frozen,'read',side_effect=lambda path,v=value:v if path==p.MANIFEST else real(path)):
                with self.assertRaises(p.frozen.OfflineStop):p.check()
    def test_namespace_or_scope_drift_refused(self):
        baseline=p.frozen.read(p.MANIFEST);real=p.frozen.read
        for key in ['namespace_sha256','frozen_scope_sha256','schedule_sha256']:
            value=copy.deepcopy(baseline);value[key]='0'*64
            with patch.object(p.frozen,'read',side_effect=lambda path,v=value:v if path==p.MANIFEST else real(path)):
                with self.assertRaises(p.frozen.OfflineStop):p.check()
    def test_required_source_set_cannot_drop_guard(self):
        value=p.frozen.read(p.MANIFEST);real=p.frozen.read;value['source_sha256'].pop('test/runtime/support/progress_sr2_journal_v01.dart')
        with patch.object(p.frozen,'read',side_effect=lambda path:value if path==p.MANIFEST else real(path)):
            with self.assertRaises(p.frozen.OfflineStop):p.check()
if __name__=='__main__':unittest.main()
