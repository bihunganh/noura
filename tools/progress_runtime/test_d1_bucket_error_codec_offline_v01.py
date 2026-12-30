"""Synthetic-only review of the existing bounded parser; never calls DEV."""
import json
import socket
import unittest
from unittest.mock import patch

from d1_bucket_error_codec_offline_v01 import BucketError, observe_bucket_error


class Response:
    def __init__(self, body, status=400, content_type='application/json', encoding=''):
        self.status, self.body, self.reads = status, body, 0
        self.headers = {'Content-Type': content_type, 'Content-Encoding': encoding}

    def getheader(self, name, default=''):
        return self.headers.get(name, default)

    def read(self, count):
        self.reads += 1
        result, self.body = self.body[:count], self.body[count:]
        return result


class CodecTests(unittest.TestCase):
    def setUp(self):
        for name in ('socket', 'create_connection', 'getaddrinfo'):
            guard = patch.object(socket, name, side_effect=AssertionError('NETWORK_FORBIDDEN'))
            guard.start()
            self.addCleanup(guard.stop)

    def observe(self, body, **kwargs):
        if isinstance(body, dict):
            body = json.dumps(body).encode()
        result = observe_bucket_error(Response(body, **kwargs), 'BUCKET_PRE')
        self.assertEqual(BucketError.from_record(result.record()), result)
        self.assertFalse(result.record()['live_allowed'])
        self.assertFalse(result.record()['mutation_allowed'])
        self.assertFalse(result.record()['retry_allowed'])
        return result

    def test_same_http400_has_distinct_semantics_and_never_authorizes_mutation(self):
        results = [self.observe({'code': code, 'statusCode': semantic}) for code, semantic in
                   [('NoSuchBucket', 404), ('InvalidJWT', 401), ('InvalidRequest', 400)]]
        self.assertEqual([r.http_status for r in results], [400, 400, 400])
        self.assertEqual([r.semantic_status for r in results], [404, 401, 400])
        self.assertEqual([r.absence_signal for r in results], [True, False, False])

    def test_legacy_absence_requires_exact_error_and_semantic404(self):
        self.assertTrue(self.observe({'error': 'Bucket not found', 'statusCode': '404'}).absence_signal)
        for body in ({'error': 'Bucket not found'}, {'message': 'Bucket not found', 'statusCode': 404},
                     {'error': 'Bucket not found', 'statusCode': 401}):
            self.assertFalse(self.observe(body).absence_signal)

    def test_conflicting_fields_do_not_classify_absent(self):
        for body in ({'code': 'NoSuchBucket', 'statusCode': 401},
                     {'code': 'InvalidJWT', 'error': 'Bucket not found', 'statusCode': 401}):
            result = self.observe(body)
            self.assertEqual(result.parse_status, 'FIELDS_CONFLICT')
            self.assertFalse(result.absence_signal)

    def test_http_status_is_not_inferred_from_semantic_status(self):
        result = self.observe({'code': 'NoSuchBucket', 'statusCode': 404}, status=403)
        self.assertEqual((result.http_status, result.semantic_status), (403, 404))
        self.assertFalse(result.absence_signal)
        self.assertTrue(self.observe({'code': 'NoSuchBucket'}, status=404).absence_signal)

    def test_untrusted_content_redirect_success_and_encoding_not_parsed(self):
        for kwargs, expected in [({'status': 302}, 'REDIRECT_REJECTED'),
                                 ({'status': 200}, 'NOT_HTTP_ERROR'),
                                 ({'content_type': 'text/html'}, 'CONTENT_TYPE_REJECTED'),
                                 ({'encoding': 'gzip'}, 'ENCODING_REJECTED')]:
            self.assertEqual(self.observe(b'{}', **kwargs).parse_status, expected)

    def test_invalid_duplicate_or_nonobject_json_fail_closed(self):
        for body in (b'{', b'[]', b'null', b'\xff',
                     b'{"code":"NoSuchBucket","code":"InvalidJWT"}',
                     b'{"statusCode":NaN}', b'{"statusCode":true}'):
            self.assertFalse(self.observe(body).absence_signal)

    def test_oversize_unknown_and_message_are_not_retained(self):
        self.assertEqual(self.observe(b'x'*5000).parse_status, 'BODY_LIMIT')
        result = self.observe({'code': 'NEW_UNTRUSTED_CODE', 'message': 'SYNTHETIC_PRIVATE_VALUE'})
        self.assertEqual(result.parse_status, 'UNKNOWN_CODE')
        self.assertNotIn('SYNTHETIC_PRIVATE_VALUE', json.dumps(result.record()))
        self.assertNotIn('NEW_UNTRUSTED_CODE', json.dumps(result.record()))

    def test_read_deadline_and_count_bounded(self):
        ticks = iter([0, 0, 16])
        result = observe_bucket_error(Response(b'{}'), 'BUCKET_PRE', monotonic=lambda: next(ticks))
        self.assertEqual(result.parse_status, 'DEADLINE_EXCEEDED')
        class Dribble(Response):
            def read(self, count):
                return b' '
        self.assertEqual(observe_bucket_error(Dribble(b''), 'BUCKET_PRE').parse_status, 'READ_LIMIT')

    def test_reader_exception_and_invalid_clock_never_expose_messages(self):
        class Broken(Response):
            def read(self, count):
                raise RuntimeError('SYNTHETIC_PRIVATE_VALUE')
        result = observe_bucket_error(Broken(b''), 'BUCKET_POST')
        self.assertEqual(result.parse_status, 'READ_FAILED')
        self.assertNotIn('SYNTHETIC_PRIVATE_VALUE', json.dumps(result.record()))
        self.assertEqual(observe_bucket_error(Response(b'{}'), 'BUCKET_PRE',
                         monotonic=lambda: float('nan')).parse_status, 'CLOCK_INVALID')

    def test_projection_cannot_be_turned_into_live_or_retry_authority(self):
        record = self.observe({'code': 'NoSuchBucket', 'statusCode': 404}).record()
        for flag in ('live_allowed', 'mutation_allowed', 'retry_allowed', 'runtime_gate', 'raw_retained'):
            forged = {**record, flag: True}
            with self.assertRaises(ValueError):
                BucketError.from_record(forged)

    def test_existing_observer_integration_uses_same_response_and_keeps_rejection(self):
        from d1_bucket_error_observer_adapter import observe_bucket_read
        class Connection(Response):
            def __init__(self, code, semantic):
                super().__init__(json.dumps({'code': code, 'statusCode': semantic}).encode())
                self.sent, self.closed = 0, False
            def connect(self):
                pass
            def request(self, method, path, body, headers):
                self.sent += 1
                self.last_method = method
            def getresponse(self):
                return self
            def close(self):
                self.closed = True
        for code, semantic in [('NoSuchBucket',404), ('InvalidJWT',401), ('InvalidRequest',400)]:
            connection = Connection(code, semantic)
            result = observe_bucket_read('BUCKET_PRE', connection, 'SIMULATED', {})
            self.assertEqual((connection.sent, connection.last_method, connection.closed), (1,'GET',True))
            self.assertEqual(result['bucket_error']['error_code'], code)
            self.assertFalse(result['transport']['diagnostic']['accepted'])
            self.assertFalse(result['deployment_allowed'])
            self.assertFalse(result['retry_allowed'])

    def test_adapter_refuses_create_before_touching_connection(self):
        from d1_bucket_error_observer_adapter import observe_bucket_read
        with self.assertRaises(ValueError):
            observe_bucket_read('BUCKET_CREATE', None, 'SIMULATED', {})


if __name__ == '__main__':
    unittest.main(verbosity=2)
