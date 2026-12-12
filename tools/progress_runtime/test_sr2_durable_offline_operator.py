import json,pathlib,tempfile,unittest
from unittest.mock import patch
import sr2_durable_offline_operator as d

class DurableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.proposal,cls.plan=d.contract.check()
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(prefix='noura-sr2-offline-')
        self.addCleanup(self.tmp.cleanup)
        self.patch=patch.object(d.contract,'check',return_value=(self.proposal,self.plan));self.patch.start();self.addCleanup(self.patch.stop)
    def operator(self):return d.DurableOfflineOperator.create(self.tmp.name)
    def tape(self):return d.OfflineResponseTape([{'id':a['id'],'status':a['expected'],'verified':True} for a in self.plan])
    def test_complete22_slots_durable_order(self):
        op=self.operator();tape=self.tape()
        for _ in range(22):self.assertTrue(op.step(tape))
        self.assertTrue(op.complete);self.assertEqual(len(list(op.root.glob('[0-9]*.json'))),66)
        self.assertEqual(d.inspect_synthetic(op.root)['status'],'COMPLETE_SYNTHETIC_NOT_LIVE')
        with self.assertRaises(d.Stopped):op.step(tape)
    def test_pending_dispatch_is_consumed_on_readonly_restart(self):
        op=self.operator();op.reserve();op.dispatch()
        self.assertEqual(d.inspect_synthetic(op.root)['status'],'CONSUMED_ADMIN_POSTFLIGHT_REQUIRED')
        with self.assertRaises(FileExistsError):self.operator()
    def test_reservation_without_dispatch_is_also_nonresumable(self):
        op=self.operator();op.reserve();self.assertFalse(d.inspect_synthetic(op.root)['resume_permitted'])
    def test_unknown_stops_and_preserves_exact_claim(self):
        op=self.operator();op.reserve();op.dispatch();op.unknown()
        before={p.name:p.read_bytes() for p in op.root.iterdir()}
        with self.assertRaises(d.Stopped):op.reserve()
        self.assertEqual(before,{p.name:p.read_bytes() for p in op.root.iterdir()})
    def test_rejected_status_or_binding_never_advances(self):
        op=self.operator();op.reserve();op.dispatch()
        with self.assertRaises(d.Stopped):op.accept({'id':self.plan[0]['id'],'status':'RAW_SECRET_NOT_WRITTEN','verified':False})
        self.assertNotIn('RAW_SECRET', ''.join(p.read_text() for p in op.root.glob('*.json')))
        self.assertEqual(d.inspect_synthetic(op.root)['completed_slots'],0)
    def test_tape_exhaustion_becomes_unknown_without_retry(self):
        op=self.operator();self.assertFalse(op.step(d.OfflineResponseTape([])))
        self.assertEqual(d.inspect_synthetic(op.root)['status'],'CONSUMED_ADMIN_POSTFLIGHT_REQUIRED')
    def test_credential_or_callable_not_accepted_as_executor(self):
        op=self.operator()
        with self.assertRaises(d.Stopped):op.step(lambda _:None)
        self.assertEqual(len(list(op.root.glob('[0-9]*.json'))),0)
    def test_journal_tamper_or_partial_file_fails_audit(self):
        op=self.operator();op.reserve();(op.root/'000.json').write_text('{partial')
        with self.assertRaises(Exception):d.inspect_synthetic(op.root)
    def test_disk_failure_blocks_further_dispatch(self):
        op=self.operator()
        with patch.object(d,'write_once',side_effect=OSError('synthetic disk failure')):
            with self.assertRaises(d.Stopped):op.reserve()
        with self.assertRaises(d.Stopped):op.dispatch()
    def test_only_synthetic_system_temp_parent_accepted(self):
        with self.assertRaises(d.Stopped):d.temp_parent(pathlib.Path('C:/dev/noura-m2-workout-20261202-151651-verified'))
    def test_live_mode_argument_denied_before_source_check(self):
        with self.assertRaises(SystemExit) as cm:d.main(['--live'])
        self.assertEqual(cm.exception.code,2)
        d.contract.check.assert_not_called()

if __name__=='__main__':unittest.main()
