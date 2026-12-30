import copy
import json
from pathlib import Path
import tempfile
import unittest

from binding_collector import persist, validate

RUN = '11111111-1111-4111-8111-111111111111'


def binding():
    return {'binding_version': 2, 'target_project': 'wuhxwgbhioooibquvbrt',
            'run_id': RUN, 'purpose': 'm2-d2-d3-runtime',
            'owners': {'A': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
                       'B': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'},
            'timezone_iana': 'Asia/Ho_Chi_Minh',
            'explicit_test_use_confirmed': True}


class BindingCollectorTest(unittest.TestCase):
    def test_exact_scope_and_idempotent_repost_preserve_original_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            self.assertEqual(persist(path, binding(), RUN), 201)
            before = (path/'accounts.binding.json').read_bytes()
            self.assertEqual(persist(path, binding(), RUN), 200)
            self.assertEqual(before, (path/'accounts.binding.json').read_bytes())

    def test_cannot_replace_a_bound_owner(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            persist(path, binding(), RUN)
            before = (path/'accounts.binding.json').read_bytes()
            changed = binding()
            changed['owners']['B'] = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
            with self.assertRaises(ValueError):
                persist(path, changed, RUN)
            self.assertEqual(before, (path/'accounts.binding.json').read_bytes())

    def test_refuses_credential_fields_even_with_otherwise_valid_binding(self):
        for field in ['password', 'access_token', 'refresh_token', 'Authorization']:
            value = binding()
            value[field] = 'synthetic'
            with self.assertRaises(ValueError):
                validate(value, RUN)
        value = binding()
        value['owners']['access_token'] = 'synthetic'
        with self.assertRaises(ValueError):
            validate(value, RUN)

    def test_wrong_scope_or_unconfirmed_pair_never_writes_a_file(self):
        candidates = []
        for key, new in [('target_project', 'wrong'), ('run_id', 'wrong'),
                         ('purpose', 'other'), ('binding_version', True),
                         ('timezone_iana', 'UTC'),
                         ('explicit_test_use_confirmed', False)]:
            value = binding()
            value[key] = new
            candidates.append(value)
        duplicate = binding()
        duplicate['owners']['B'] = duplicate['owners']['A']
        candidates.append(duplicate)
        malformed = binding()
        malformed['owners']['A'] = '../outside'
        candidates.append(malformed)
        with tempfile.TemporaryDirectory() as directory:
            for value in candidates:
                with self.assertRaises(ValueError):
                    persist(Path(directory), copy.deepcopy(value), RUN)
            self.assertEqual(list(Path(directory).iterdir()), [])


if __name__ == '__main__':
    unittest.main()
