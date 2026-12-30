from copy import deepcopy
import unittest
import progress_native_checkpoints as n

class CheckpointTests(unittest.TestCase):
    def reject(self,mutate):
        value=n.synthetic_model();mutate(value)
        with self.assertRaises(Exception):n.assess_model(value)

    def test_complete_model_remains_not_native_pass(self):
        value=n.synthetic_model();result=n.assess_model(value)
        self.assertEqual(result['status'],'MODEL_VALIDATED_NOT_NATIVE_PASS')
        self.assertEqual(result['checkpoints'],28);self.assertEqual(result['process_instances'],8)
        self.assertEqual(len(value['events']),35)
        self.assertEqual(set(result['runtime_cases'].values()),{'NOT_RUN'})

    def test_fake_live_label_cannot_be_accepted(self):
        self.reject(lambda v:v.update(evidence_kind='ANDROID_NATIVE_DIAG_CAPTURE'))

    def test_missing_checkpoint_and_extra_action_rejected(self):
        self.reject(lambda v:v['events'].pop())
        self.reject(lambda v:v['events'].append(deepcopy(v['events'][-1])))

    def test_wrong_key_target_or_backend_digest_rejected(self):
        self.reject(lambda v:v['events'][1].update(row_sha256=n.row_digest(2)))
        self.reject(lambda v:v['events'][1].update(row_sha256=n.row_digest(1,'https://other-synthetic.invalid')))

    def test_boolean_type_confusion_not_numeric_version_or_pid(self):
        self.reject(lambda v:v['events'][0].update(schema_version=True))
        self.reject(lambda v:v['events'][1].update(pid=True))

    def test_graceful_reopen_without_observed_process_end_rejected(self):
        self.reject(lambda v:v['events'][4].update(observed_pid_absent=False))
        self.reject(lambda v:v['events'][4].update(type='SQLITE_CLOSED'))

    def test_reused_instance_and_stale_pid_rejected(self):
        self.reject(lambda v:v['events'][5].update(instance_id=v['events'][0]['instance_id']))
        self.reject(lambda v:v['events'][4].update(old_pid=1))

    def test_unobserved_restart_or_boot_swap_rejected(self):
        self.reject(lambda v:v['events'][2].update(instance_id=n.uid(777)))
        self.reject(lambda v:v['events'][5].update(boot_id=n.uid(777)))

    def test_orderly_reboot_needs_new_boot_identity(self):
        def same_boot(v):
            event=next(e for e in v['events'] if e['type']=='ORDERLY_REBOOT')
            event['next_boot_id']=event['previous_boot_id']
        self.reject(same_boot)

    def test_duplicate_sequence_and_clock_rejected(self):
        self.reject(lambda v:v['events'][2].update(sequence=1))
        self.reject(lambda v:v['events'][2].update(host_ns=1))

    def test_late_old_callback_or_second_execute_rejected(self):
        self.reject(lambda v:v['events'][6].update(instance_id=v['events'][0]['instance_id']))
        self.reject(lambda v:v['events'][7].update(executes=2))

    def test_raw_rows_auth_requests_and_disk_full_pass_not_allowed(self):
        self.reject(lambda v:v['events'][1].update(canonical_synthetic_row='private'))
        self.reject(lambda v:v['events'][-1].update(auth_requests=1))
        def disk(v):next(e for e in v['events'] if e.get('action')=='NP06.probe')['real_disk_full']='PASS'
        self.reject(disk)

if __name__=='__main__':unittest.main()
