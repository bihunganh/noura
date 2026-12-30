import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
import unittest

import d1_source_pass_offline_v01 as source
import d1_channel_phase_offline_v01 as phase


class Sources(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(prefix='noura-source-SYNTHETIC-')
        self.root=Path(self.tmp.name).resolve();self.file=self.root/'input.bin'
        self.file.write_bytes(b'APPROVED')

    def tearDown(self):
        self.assertEqual(self.root.parent,Path(tempfile.gettempdir()).resolve())
        self.assertTrue(self.root.name.startswith('noura-source-SYNTHETIC-'))
        self.tmp.cleanup()

    def validator(self):
        if self.file.read_bytes()!=b'APPROVED':raise source.SourceRejected()
        return {'static':'valid'}

    def test_static_proof_rehashes_same_size_same_mtime_changes(self):
        proof,value=source.VerifiedSources.compile(self.validator)
        import os
        stamp=self.file.stat();self.file.write_bytes(b'TAMPERED')
        os.utime(self.file,ns=(stamp.st_atime_ns,stamp.st_mtime_ns))
        with self.assertRaises(source.SourceRejected):proof.verify()

    def test_additional_pins_cannot_override_an_observed_dependency(self):
        proof,_=source.VerifiedSources.compile(self.validator)
        with self.assertRaises(source.SourceRejected):proof.add_expected({str(self.file):'0'*64})
        self.assertEqual(proof.verify().files,1)

    def test_recursive_inventory_rejects_extra_and_missing_files(self):
        def validator():
            files=list(self.root.rglob('*'))
            if len(files)!=1:raise source.SourceRejected()
            return self.validator()
        proof,_=source.VerifiedSources.compile(validator)
        extra=self.root/'extra.json';extra.write_text('{}')
        with self.assertRaises(source.SourceRejected):proof.verify()
        extra.unlink();self.file.unlink()
        with self.assertRaises(Exception):proof.verify()

    def test_concurrent_change_during_bootstrap_is_not_adopted(self):
        ready=threading.Event();changed=threading.Event()
        def writer():
            ready.wait();self.file.write_bytes(b'TAMPERED');changed.set()
        thread=threading.Thread(target=writer);thread.start()
        def validator():
            self.validator();ready.set()
            if not changed.wait(3):raise AssertionError('WRITER')
            return True
        try:
            with self.assertRaises(source.SourceRejected):source.VerifiedSources.compile(validator)
        finally:ready.set();thread.join(3)

    def test_bootstrap_denies_non_readonly_file_operations_and_restores_state(self):
        original=sys.dont_write_bytecode
        def invalid():return (self.root/'forbidden').write_text('NO')
        with self.assertRaises(source.SourceRejected):source.VerifiedSources.compile(invalid)
        self.assertFalse((self.root/'forbidden').exists())
        self.assertEqual(sys.dont_write_bytecode,original)
        self.assertIsNone(source._TRACE.get())

    def test_bootstrap_denies_delete_without_altering_the_input(self):
        with self.assertRaises(source.SourceRejected):source.VerifiedSources.compile(self.file.unlink)
        self.assertEqual(self.file.read_bytes(),b'APPROVED')

    def test_static_guard_does_not_cache_returned_authority(self):
        calls=[]
        def validator():calls.append(1);return self.validator()
        proof,_=source.VerifiedSources.compile(validator)
        proof.verify();proof.verify()
        self.assertEqual(len(calls),1)
        self.assertFalse(proof.metadata()['authority_cached'])
        self.assertFalse(proof.metadata()['byte_hash_cache_across_passes'])

    def test_git_index_drift_is_checked_after_static_bootstrap(self):
        def git(*args):return subprocess.run(['git',*args],cwd=self.root,check=True,capture_output=True).stdout.strip()
        git('init','-b','synthetic')
        git('-c','user.name=Synthetic','-c','user.email=synthetic@example.invalid','commit','--allow-empty','-m','fixture')
        def validator():
            self.validator()
            if git('branch','--show-current')!=b'synthetic':raise source.SourceRejected()
            git('rev-parse','HEAD')
            if git('diff','--cached','--name-only'):raise source.SourceRejected()
            return True
        proof,_=source.VerifiedSources.compile(validator)
        git('add','input.bin')
        with self.assertRaises(source.SourceRejected):proof.verify()


class Diagnostics(unittest.TestCase):
    def test_codec_denies_raw_values_unknown_phases_and_authority(self):
        value=phase.record('SOURCE','SOURCE_REJECTED',time.monotonic())
        for edit in [{'raw_exception':'SYNTHETIC_PRIVATE'},{'code':'SYNTHETIC_PRIVATE'},
                     {'phase':'UNKNOWN'},{'phase':[]},{'code':{}},{'runtime_gate':True},{'elapsed_ms':True}]:
            with self.assertRaises(phase.ChannelRejected):phase.encode({**value,**edit})

    def test_exception_only_prints_fixed_safe_message(self):
        error=phase.ChannelRejected('FRAME','RPC_READ_TIMEOUT')
        self.assertEqual(str(error),'D1_CHANNEL_REJECTED')
        value=phase.record(error.phase,error.code,time.monotonic())
        self.assertEqual(json.loads(phase.encode(value))['code'],'RPC_READ_TIMEOUT')


if __name__=='__main__':unittest.main()
