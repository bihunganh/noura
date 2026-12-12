"""Reuse the reviewed 31-case suite for fresh-ID manual input replacement.
Module substitutions here are test fixtures only; operational modules are copies.
"""
from unittest.mock import patch
import unittest

import test_d1_private_input_v02 as base
import test_d1_deployment_v05 as metadata_fixture
import d1_private_input_v02_retry1 as replacement

ORIGINAL_CHILD = base.private_child


def retry_child(p, root, blocked, status):
    base.bridge = replacement
    base.d = replacement.d
    return ORIGINAL_CHILD(p, root, blocked, status)


class Tests(base.Tests):
    @classmethod
    def setUpClass(cls):
        cls.p = replacement.d.check_package()
        replacement.d.baseline.reader()

    def setUp(self):
        self.retry_patches = [patch.object(base, 'bridge', replacement),
                              patch.object(base, 'd', replacement.d),
                              patch.object(base, 'private_child', retry_child),
                              patch.object(metadata_fixture, 'd', replacement.d)]
        for item in self.retry_patches:
            item.start()
        super().setUp()

    def tearDown(self):
        try:
            super().tearDown()
        finally:
            for item in reversed(self.retry_patches):
                item.stop()


if __name__ == '__main__':
    unittest.main()
