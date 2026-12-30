"""Read-only reproducibility check for the debug projection (run at repo root)."""

import unittest
from pathlib import Path
from unittest.mock import patch

from render_local_catalog_pilot import render


class LocalPilotProjectionTest(unittest.TestCase):
    def test_committed_projection_is_exactly_reproducible(self):
        self.assertEqual(
            render(),
            Path('lib/development/local_catalog_pilot_data.dart').read_text(
                encoding='utf-8'
            ),
        )

    def test_rejects_changed_snapshot_without_writing_manifest(self):
        raw = Path('data/food_catalog/manifest.v1.json').read_bytes()
        changed_nutrients = raw.replace(b'"calories_per_100g": 112',
                                         b'"calories_per_100g": 113', 1)
        self.assertNotEqual(changed_nutrients, raw)
        for changed in (raw + b'\n', raw.replace(b'curation', b'approved', 1),
                        changed_nutrients):
            with self.subTest(change=changed[-16:]), patch(
                'render_local_catalog_pilot.Path.read_bytes', return_value=changed
            ):
                with self.assertRaisesRegex(ValueError, 'separately versioned contract'):
                    render()

    def test_lf_and_crlf_checkout_render_identically(self):
        raw = Path('data/food_catalog/manifest.v1.json').read_bytes()
        expected = render()
        lf = raw.replace(b'\r\n', b'\n')
        for representation in (lf, lf.replace(b'\n', b'\r\n')):
            with patch('render_local_catalog_pilot.Path.read_bytes',
                       return_value=representation):
                self.assertEqual(render(), expected)


if __name__ == '__main__':
    unittest.main()
