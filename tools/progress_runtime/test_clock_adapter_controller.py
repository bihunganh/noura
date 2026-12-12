from pathlib import Path
import contextlib
import io
import tempfile
import unittest
from unittest.mock import patch

import clock_adapter_controller as a


class AdapterTests(unittest.TestCase):
    def test_build_package_and_consumed_claims_remain_valid(self):
        w,_=a.package()
        self.assertFalse(w['live_permitted']);self.assertFalse(w['measurement_start_approved'])
        self.assertIsNone(w['measurement_run_id'])

    def test_serve_closed_before_root_helper_input_and_old_controller(self):
        with patch.object(a,'root',side_effect=AssertionError('ROOT')),patch.object(a.frozen,'Controller',side_effect=AssertionError('CONTROLLER')):
            result=io.StringIO()
            with contextlib.redirect_stderr(result),contextlib.redirect_stdout(result):
                self.assertEqual(a.main(['--serve']),2)
            self.assertIn('CLOCK_ADAPTER_MEASUREMENT_NOT_APPROVED',result.getvalue())

    def test_old_clock_start_does_not_authorize_adapter(self):
        w={'live_permitted':True,'measurement_start_approved':True,'measurement_run_id':'00000000-0000-4000-8000-000000000001',
           'consumed_clock_run_id':'ac7e6c17-4326-4b10-a6b1-879a3e9072ae','start_authorization_file':'docs/m3/PROGRESS_M3_CLOCK_START_20261207.json','source_sha256':{}}
        with self.assertRaisesRegex(a.frozen.ClockError,'ADAPTER_START_PIN'):a.permit(w)

    def test_old_clock_identity_is_never_reused(self):
        run='ac7e6c17-4326-4b10-a6b1-879a3e9072ae'
        with self.assertRaisesRegex(a.frozen.ClockError,'ADAPTER_RUN_ID'):
            a.permit({'live_permitted':True,'measurement_start_approved':True,'measurement_run_id':run,'consumed_clock_run_id':run})

    def test_changed_adapter_source_pin_rejected_with_no_source_edit(self):
        w=a.frozen.read(a.CAPSULE);w['source_sha256']['tools/progress_runtime/clock_scope_adapter.mjs']='0'*64
        with tempfile.TemporaryDirectory() as tmp:
            file=Path(tmp)/'capsule.json';a.frozen.write(file,w)
            with self.assertRaisesRegex(a.frozen.ClockError,'ADAPTER_SOURCE_PIN'):a.package(file)


if __name__=='__main__':unittest.main()
