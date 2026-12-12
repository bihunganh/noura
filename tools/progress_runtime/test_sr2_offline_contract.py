"""RAM-only SR2 contract models. No Auth, root allocation or network."""
from copy import deepcopy
import contextlib
import io
import json
import pathlib
import subprocess
import sys
import unittest
import sr2_offline_contract as s

class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.scope,cls.parent,_,_=s.frozen_inputs()
        cls.proposal=s.read(s.PROPOSAL)
        cls.plan=s.compile_plan(cls.scope)

    def test_real_package_and_unchanged_frozen_parent(self):
        p,plan=s.check();self.assertEqual(len(plan),22)
        self.assertFalse(p['live_permitted']);self.assertFalse(p['live_operator_implemented'])

    def test_exact_channels_and_no_mutation_or_storage(self):
        self.assertEqual(sum('/auth/' in x['path'] for x in self.plan),6)
        self.assertEqual(sum(x['path'].endswith('read_progress_context') for x in self.plan),2)
        self.assertEqual(sum(x['path'].endswith('read_progress_snapshot') for x in self.plan),5)
        self.assertEqual(sum(x['path'].endswith('lookup_progress_receipt') for x in self.plan),5)
        self.assertEqual(sum(x['actor']=='admin' for x in self.plan),4)

    def test_proposal_rejects_all_enable_flags(self):
        for key in ['live_permitted','Auth_allowed','DEV_metadata_allowed','fixture_writes_allowed',
                    'Storage_allowed','Flutter_write_gate','live_operator_implemented']:
            for value in [True,1,'false',None]:
                with self.subTest(key=key,value=value):
                    bad=deepcopy(self.proposal);bad[key]=value
                    with self.assertRaises(s.OfflineStop):s.validate_proposal(bad,self.scope,self.parent['run_id'])

    def test_frozen_ids_data_or_budget_cannot_be_reinterpreted(self):
        for change in [lambda p:p.update(planned_run_id=self.scope['run_id']),
                       lambda p:p.update(planned_run_id=self.parent['run_id']),
                       lambda p:p['budget'].update(total=23),
                       lambda p:p['budget'].update(mutation=False),
                       lambda p:p['actors']['A'].update(email_alias=s.ALIASES['B']),
                       lambda p:p.update(schedule_sha256='0'*64),
                       lambda p:p.update(namespace_sha256='0'*64),
                       lambda p:p.update(requires_new_owner_start=False),
                       lambda p:p.update(unknown='forbidden')]:
            bad=deepcopy(self.proposal);change(bad)
            with self.assertRaises(s.OfflineStop):s.validate_proposal(bad,self.scope,self.parent['run_id'])

    def test_only_offline_cli_modes_exist(self):
        for mode in ['--live','--Auth','--reserve-admin','--credentials','--child-check','--activate']:
            output=io.StringIO()
            with contextlib.redirect_stderr(output),self.assertRaises(SystemExit) as caught:
                s.main([mode])
            self.assertEqual(caught.exception.code,2)
            self.assertEqual(output.getvalue(),'SR2_OFFLINE_ONLY_NO_AUTH_MODE\n')

    def test_unknown_rpc_cannot_compile(self):
        bad=deepcopy(self.scope);bad['schedule'][4]['action']='execute'
        with self.assertRaises(s.OfflineStop):s.compile_plan(bad)

    def test_model_accepts_exact_order_only_as_synthetic_contract(self):
        model=s.OfflineOrderModel(self.plan)
        for action in self.plan:
            model.reserve(action);model.dispatch();model.accept(action['expected'],'VERIFIED')
        self.assertTrue(model.complete)
        with self.assertRaises(s.OfflineStop):model.reserve(self.plan[0])

    def test_no_second_reserve_dispatch_or_reply(self):
        model=s.OfflineOrderModel(self.plan);model.reserve(self.plan[0])
        with self.assertRaises(s.OfflineStop):model.reserve(self.plan[0])
        with self.assertRaises(s.OfflineStop):model.accept('VALIDATED_PROJECT','VERIFIED')
        model.dispatch()
        with self.assertRaises(s.OfflineStop):model.dispatch()
        model.accept('VALIDATED_PROJECT','VERIFIED')
        with self.assertRaises(s.OfflineStop):model.accept('VALIDATED_PROJECT','VERIFIED')

    def test_slot_binding_actor_method_and_foreign_path_rejected(self):
        for key,value in [('id','PROJECT_POST'),('actor','B'),('method','POST'),('path','/storage/v1/object')]:
            bad=deepcopy(self.plan[0]);bad[key]=value
            with self.assertRaises(s.OfflineStop):s.OfflineOrderModel(self.plan).reserve(bad)

    def test_unknown_and_rejected_response_stick_without_reset_api(self):
        for unknown in [False,True]:
            model=s.OfflineOrderModel(self.plan);model.reserve(self.plan[0]);model.dispatch()
            if unknown:model.unknown()
            else:
                with self.assertRaises(s.OfflineStop):model.accept('INVALID_PROJECT','VERIFIED')
            self.assertFalse(model.complete)
            with self.assertRaises(s.OfflineStop):model.reserve(self.plan[1])
            with self.assertRaises(s.OfflineStop):model.accept('VALIDATED_PROJECT','VERIFIED')
            self.assertFalse(hasattr(model,'reset'))

    def test_unverified_HTTP200_is_not_an_accepted_SDK_reply(self):
        model=s.OfflineOrderModel([self.plan[6]])
        model.reserve(self.plan[6]);model.dispatch()
        with self.assertRaises(s.OfflineStop):model.accept(200,'UNVERIFIED')
        self.assertFalse(model.complete)

    def test_bool_is_not_http_status(self):
        model=s.OfflineOrderModel([self.plan[2]]);model.reserve(self.plan[2]);model.dispatch()
        with self.assertRaises(s.OfflineStop):model.accept(True,'VERIFIED')

if __name__=='__main__':unittest.main()
