import copy
import importlib.util
import json
import re
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('batch_m6', Path(__file__).with_name('prepare.py'))
batch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(batch)


class Batch(unittest.TestCase):
    def setUp(self):
        self.base, self.rows = batch.prepare()

    def test_exact_additions_and_retained_records(self):
        data = batch.validate(self.base,self.rows)
        self.assertEqual(len(data['warnings']),7)
        self.assertEqual(len(data['additions']),44)
        retained = {r['catalog_key'] for r in self.base}
        self.assertFalse(retained & {r['catalog_key'] for r in data['additions']})
        self.assertEqual(json.loads(batch.OUTPUT.read_text('utf8')),data)
        sql = batch.proposal(data)
        self.assertEqual(batch.SQL.read_text('utf8'),sql)
        self.assertEqual(re.findall(r'INSERT INTO (\w+\.\w+)',sql),['public.catalog_foods'])
        self.assertNotRegex(sql.upper(),r'\b(UPDATE|DELETE|UPSERT|GRANT|REVOKE|ALTER|TRUNCATE)\b')
        self.assertEqual(json.loads(sql.split('$data$')[3]), data['additions'])

    def test_reject_bad_sources_weights_and_identity(self):
        for i,k,v in [(40,'calories_per_100g',None),(40,'calories_per_100g',117),
                      (1,'protein_per_100g',-1),(40,'source_type','user'),
                      (40,'display_name',self.rows[0]['display_name']),
                      (40,'preparation_state',''),(40,'license_note',''),
                      (45,'source_reference',self.rows[40]['source_reference']),
                      (0,'reviewed_at','2026-12-15T00:00:00Z')]:
            rows=copy.deepcopy(self.rows)
            rows[i][k]=v
            with self.subTest(field=k,val=v),self.assertRaises(ValueError):
                batch.validate(self.base,rows)


if __name__ == '__main__':
    unittest.main()
