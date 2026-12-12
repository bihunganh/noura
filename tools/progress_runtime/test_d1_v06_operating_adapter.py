"""D1v06 grant/manifest boundaries plus inherited guards, synthetic roots only."""
from contextlib import ExitStack
import os
from pathlib import Path
import time
import unittest
from unittest.mock import patch

import d1_private_input_v03 as bridge
import d1_launcher_v06 as launcher
import test_d1_private_input_v02 as base
import test_d1_deployment_v05 as metadata_fixture

d=bridge.d
ORIGINAL_CHILD=base.private_child
REAL_CHECK=d.check_package


def console_proof(context,parent_pid):
    """Only for owned synthetic fixture paths, no real process is launched."""
    from d1_retry2_channel_diagnostic_offline_v01 import synthetic_root
    synthetic_root(context.root.parent)
    d.write(context.root/'console-launch-intent.json',bridge.signed(launcher.intent_body(context),context.controller_seal))
    launcher.claim_spawn(context.p)
    d.write(context.root/'console-launched.json',bridge.signed({
        'kind':'D1V06_CONSOLE_LAUNCHED','input_claim_sha256':context.claim_sha,
        'launch_intent_sha256':d.digest(context.root/'console-launch-intent.json'),
        'spawn_intent_sha256':d.digest(context.root/'console-spawn-intent.json'),
        'console_pid':parent_pid,'started_at':d.now().isoformat(),
        'executable':context.p['console_host_executable'],'wrapper_sha256':d.digest(launcher.WRAPPER),
        'raw_output_captured':False,'automatic_retry':False},context.controller_seal))


class Fixture(base.Fixture):
    def __init__(self,p):
        super().__init__(p)
        self.grant.update(kind='NOURA_D1V06_EXPLICIT_TWO_PHASE_OWNER_START',
            operations_manifest_sha256=d.digest(d.MANIFEST),credential_scope_approved=True,
            credential_policy=p['credential_policy'])
        self.auth.write_bytes(d.canonical(self.grant))

    def prepare(self):
        context=super().prepare()
        console_proof(context,os.getpid())
        return context


def private_child(p,root,blocked,status):
    base.bridge=bridge;base.d=d
    return ORIGINAL_CHILD(p,root,blocked,status)


class Guards(base.Tests):
    @classmethod
    def setUpClass(cls):cls.p=REAL_CHECK();d.baseline.reader()

    def setUp(self):
        self.extra=[patch.object(base,'bridge',bridge),patch.object(base,'d',d),
                    patch.object(base,'private_child',private_child),patch.object(metadata_fixture,'d',d)]
        for item in self.extra:item.start()
        self.f=Fixture(self.p)

    def tearDown(self):
        try:self.f.close()
        finally:
            for item in reversed(self.extra):item.stop()

    def test_old_grant_kind_or_wrong_manifest_cannot_authorize_v06(self):
        for edit in [{'kind':'NOURA_D1V05_EXPLICIT_TWO_PHASE_OWNER_START'},
                     {'operations_manifest_sha256':'0'*64},{'credential_scope_approved':False},
                     {'credential_policy':{'anything':'else'}}]:
            self.f.auth.write_bytes(d.canonical({**self.f.grant,**edit}))
            with self.assertRaises(Exception):bridge.grant(self.f.p)

    def test_missing_launch_receipt_cannot_reach_reader(self):
        self.f.prepare();(self.f.input/'console-launched.json').unlink()
        # Avoid waiting: an existing invalid receipt is also denied before prompts.
        d.write(self.f.input/'console-launched.json',{'invalid':True})
        with patch.object(bridge.getpass,'getpass',side_effect=AssertionError('PROMPT')) as reader:
            with self.assertRaises(Exception):bridge.worker(self.f.p)
        reader.assert_not_called()

    def test_cross_parent_launch_receipt_rejected(self):
        self.f.prepare()
        with self.assertRaises(Exception):launcher.require_console_parent(self.f.context,os.getpid()+1)

    def test_manifest_exact_twenty_argument_hashes_and_immutable_SQL(self):
        manifest=d.read(d.MANIFEST)
        broker=d.Broker(self.f.root/'arguments-only',self.f.p,b'SYNTHETIC_D1V03_LOCAL_SEAL_ONLY___',_test_source='SIMULATED')
        self.assertEqual(len(manifest['slots']),20)
        for row,slot in zip(manifest['slots'],d.SLOTS):
            tool,args=broker.arguments(slot)
            self.assertEqual(row['slot'],slot);self.assertEqual(row['operation'],tool)
            self.assertEqual(row['arguments_sha256'],d.fp(args))
        self.assertEqual(sum(x['mutating'] for x in manifest['slots']),3)

    def test_prepared_template_never_counts_as_owner_approval(self):
        template=d.read(d.ROOT/'docs/m3/PROGRESS_M3_D1_V06_OWNER_GRANT_TEMPLATE_20261208.json')
        self.f.auth.write_bytes(d.canonical(template))
        with self.assertRaises(Exception):bridge.prepare(self.f.p)
        self.assertFalse(self.f.input.exists())

    def test_operating_transport_still_requires_claim_before_constructor(self):
        self.f.begin()
        with patch.object(d.wire.http.client,'HTTPSConnection',side_effect=AssertionError('TLS')) as factory:
            with self.assertRaises(Exception):d.wire.Wire(base.KEYS).dispatch('REST_CONFIG_PRE')
        factory.assert_not_called()


if __name__=='__main__':unittest.main()
