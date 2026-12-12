"""Local-only header serialization, privacy and known client exception classes."""
import http.client
import io
import subprocess
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

import d1_header_input_offline_v01 as h

KEYS={'management':'sbp_SYNTHETIC','storage':'sb_secret_SYNTHETIC'}
SECRET='SYNTHETIC_PRIVATE_KEY_DO_NOT_LOG'


class Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):h.check_sources()

    def check(self,keys,code,field='MANAGEMENT'):
        result=h.check_keys(keys);self.assertEqual((result['code'],result['field']),(code,field))
        self.assertNotIn(SECRET,h.encode(result).decode());return result

    def test_valid_headers_buffered_without_network_or_endheaders(self):
        with patch.object(http.client.HTTPConnection,'connect',side_effect=AssertionError('network')),patch.object(http.client.HTTPConnection,'send',side_effect=AssertionError('send')),patch.object(http.client.HTTPConnection,'endheaders',side_effect=AssertionError('flush')):
            result=self.check(KEYS,'INPUT_VALID_HEADER_SERIALIZABLE','NONE')
        self.assertFalse(result['provider_verified']);self.assertFalse(result['live_allowed'])

    def test_type_empty_size_and_keyset_codes(self):
        for keys in [None,{},dict(KEYS,raw_key=SECRET)]:self.check(keys,'KEYSET_INVALID','NONE')
        for value,code in [(None,'VALUE_NOT_TEXT'),(True,'VALUE_NOT_TEXT'),('', 'VALUE_EMPTY'),('sbp_'+SECRET*300,'VALUE_TOO_LARGE')]:
            self.check(dict(KEYS,management=value),code)

    def test_unicode_control_and_whitespace_never_normalized(self):
        for char in ['…','\u200b','đ','é']:
            self.check(dict(KEYS,management='sbp_'+SECRET+char),'NON_ASCII')
        for char in ['\r','\n','\t','\0','\x7f']:
            self.check(dict(KEYS,management='sbp_'+SECRET+char),'CONTROL_CHARACTER')
        self.check(dict(KEYS,management='sbp_'+SECRET+' '),'WHITESPACE')

    def test_prefix_and_exact_documentation_placeholders(self):
        self.check(dict(KEYS,management='Bearer sbp_'+SECRET),'WHITESPACE')
        self.check(dict(KEYS,management='`sbp_'+SECRET+'`'),'PREFIX_MISMATCH')
        for suffix in ('...','xxx'):self.check(dict(KEYS,management='sbp_'+suffix),'LITERAL_PLACEHOLDER')
        self.check(dict(KEYS,storage='sb_secret_...'),'LITERAL_PLACEHOLDER','STORAGE')

    def test_does_not_invent_provider_alphabet_or_minimum_length(self):
        result=self.check(dict(KEYS,management='sbp_A._-~+'),'INPUT_VALID_HEADER_SERIALIZABLE','NONE')
        self.assertFalse(result['provider_verified'])

    def test_storage_report_is_fixed_label_not_value(self):
        self.check(dict(KEYS,storage='sb_secret_'+SECRET+'…'),'NON_ASCII','STORAGE')

    def test_nontext_objects_not_stringified(self):
        class Toxic:
            def __str__(self):raise AssertionError(SECRET)
            def __repr__(self):raise AssertionError(SECRET)
        self.check(dict(KEYS,management=Toxic()),'VALUE_NOT_TEXT')

    def test_header_serializer_errors_sanitized(self):
        for error,code in [(UnicodeEncodeError('ascii',SECRET,0,1,SECRET),'HEADER_ENCODING_FAILURE'),(ValueError(SECRET),'HEADER_VALUE_REJECTED'),(RuntimeError(SECRET),'HEADER_CLIENT_FAILURE')]:
            with patch.object(http.client.HTTPConnection,'putheader',side_effect=error):self.check(KEYS,code)

    def test_header_validation_does_not_replace_or_mutate_values(self):
        keys=dict(KEYS);before=dict(keys);h.check_keys(keys);self.assertEqual(keys,before)

    def test_request_phase_exception_classes_without_message(self):
        for error,code in [(UnicodeEncodeError('ascii',SECRET,0,1,SECRET),'HEADER_ENCODING_FAILURE'),(ValueError(SECRET),'REQUEST_VALUE_REJECTED'),(TypeError(SECRET),'REQUEST_TYPE_REJECTED'),(http.client.InvalidURL(SECRET),'REQUEST_TARGET_REJECTED'),(http.client.CannotSendRequest(SECRET),'REQUEST_STATE_REJECTED')]:
            result=h.classify_request_error(error,'REQUEST');self.assertEqual(result['code'],code)
            self.assertNotIn(SECRET,h.s.canonical(result).decode());self.assertFalse(result['original_v04_cause_proven'])

    def test_encoding_error_elsewhere_not_called_header_failure(self):
        result=h.classify_request_error(UnicodeDecodeError('utf8',b'x',0,1,SECRET),'BODY')
        self.assertEqual(result['phase'],'BODY');self.assertNotEqual(result['code'],'HEADER_ENCODING_FAILURE')
        self.assertEqual(h.classify_request_error(ValueError(SECRET),SECRET)['phase'],'UNKNOWN')

    def test_toxic_exception_str_and_repr_never_called(self):
        class Toxic(ValueError):
            def __str__(self):raise AssertionError(SECRET)
            def __repr__(self):raise AssertionError(SECRET)
        result=h.classify_request_error(Toxic(SECRET),'REQUEST');self.assertNotIn(SECRET,h.s.canonical(result).decode())

    def test_strict_codec_rejects_secret_fields_or_permission_flip(self):
        good=h.check_keys(KEYS)
        for key,value in [('raw_key',SECRET),('code',SECRET),('field',SECRET),('provider_verified',True),('live_allowed',True),('runtime_gate',True),('accepted',1)]:
            with self.assertRaises(h.SafeError) as caught:h.encode({**good,key:value})
            self.assertNotIn(SECRET,str(caught.exception))

    def test_CLI_no_key_prompt_live_or_secret_value_echo(self):
        stream=io.StringIO()
        with redirect_stdout(stream):self.assertEqual(h.main(['--check']),0)
        self.assertIn('OFFLINE_SOURCE_CHECK_PASS',stream.getvalue())
        result=subprocess.run(['python',str(h.Path(h.__file__)),'--key',SECRET],capture_output=True)
        self.assertEqual(result.returncode,2);self.assertNotIn(SECRET.encode(),result.stdout+result.stderr)

    def test_frozen_d1v04_claim_and_46files_match(self):
        c=h.check_sources();self.assertEqual(len(c['protected_source_sha256']),752)
        self.assertEqual(len(c['D1v04_run_files_sha256']),46)


if __name__=='__main__':unittest.main()
