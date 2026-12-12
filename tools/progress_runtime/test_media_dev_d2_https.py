import unittest
import io
import json
from unittest.mock import patch
import media_dev_d2_package as package
import media_dev_d2_https as adapter


class Connection:
    def __init__(self): self.calls=[]
    def connect(self): self.calls.append('connect')


class BindingTests(unittest.TestCase):
    def run_args(self, **changes):
        args={'slot':'BUCKET_PRE','connection':Connection(),
              'headers':{'apikey':'sb_secret_SYNTHETIC'},'source':'SIMULATED',
              'admit':lambda sha,slot:True,'record_intent':lambda sha,slot,args:True}
        args.update(changes);return args

    def test_missing_or_denied_admission_has_zero_connect(self):
        for changes in [{'admit':None},{'admit':lambda *a:False},
                        {'record_intent':lambda *a:False}, {'slot':'BUCKET_VERIFY'},
                        {'source':'FIXED_TLS'}, {'headers':{'apikey':'bad\r\nsecret'}}]:
            args=self.run_args(**changes)
            with self.subTest(changes=changes), self.assertRaises(ValueError): adapter.observe(**args)
            self.assertEqual(args['connection'].calls,[])

    def test_claim_recording_is_before_existing_observer(self):
        events=[]
        def admit(sha,slot):
            self.assertEqual(len(sha),64);events.append('admit');return True
        def record(sha,slot,args):
            self.assertEqual(args['arguments']['path'],'/storage/v1/bucket/progress-private');events.append('record');return True
        def observe(*a):events.append('observer');return {'transport':{},'bucket_error':None}
        with patch.object(adapter,'observe_bucket_read',side_effect=observe):
            value=adapter.observe(**self.run_args(admit=admit,record_intent=record))
        self.assertEqual(events,['admit','record','observer'])
        self.assertFalse(value['D2_missing_bucket_prerequisite'])

    def test_exact_semantic_code_accepted_for_new_plan_without_rewriting_http(self):
        projection={'parse_status':'PARSED_CODE','error_code':'NoSuchBucket','semantic_status':404,'http_status':400,'raw_retained':False}
        original={'transport':{'diagnostic':{'status':400,'accepted':False}},'bucket_error':projection}
        with patch.object(adapter,'observe_bucket_read',return_value=original):
            result=adapter.observe(**self.run_args())
        self.assertTrue(result['D2_missing_bucket_prerequisite'])
        self.assertIs(result['existing_observation'],original)
        self.assertEqual(original['transport']['diagnostic']['status'],400)
        self.assertFalse(result['deployment_authorized_by_observation'])

    def test_general_400_wrong_error_or_status_never_proves_missing(self):
        for patch_value in [{'error_code':'AccessDenied'},{'semantic_status':400},
                            {'parse_status':'UNPARSED'},{'raw_retained':True}]:
            p={'parse_status':'PARSED_CODE','error_code':'NoSuchBucket','semantic_status':404,'http_status':400,'raw_retained':False,**patch_value}
            with self.subTest(patch=patch_value), patch.object(adapter,'observe_bucket_read',return_value={'transport':{},'bucket_error':p}):
                self.assertFalse(adapter.observe(**self.run_args())['D2_missing_bucket_prerequisite'])

    def test_postflight_absence_is_not_success_or_preflight_permission(self):
        p={'parse_status':'PARSED_CODE','error_code':'NoSuchBucket','semantic_status':404,'http_status':400,'raw_retained':False}
        with patch.object(adapter,'observe_bucket_read',return_value={'transport':{},'bucket_error':p}):
            r=adapter.observe(**self.run_args(slot='BUCKET_POST'))
        self.assertFalse(r['D2_missing_bucket_prerequisite'])

    def test_create_uses_exact_body_no_secret_in_record(self):
        captured=[]
        def observe(slot,conn,source,headers,body):captured.append(body);return {'summary':{'name':'progress-private'}}
        with patch.object(adapter.observer,'observe',side_effect=observe):
            r=adapter.observe(**self.run_args(slot='BUCKET_CREATE',headers={'apikey':'sb_secret_SYNTHETIC','content-type':'application/json'}))
        self.assertEqual(__import__('json').loads(captured[0]),package.check()['bucket_create']['body'])
        self.assertNotIn('SYNTHETIC',captured[0]);self.assertFalse(r['automatic_retry'])

    def test_wrong_key_kind_duplicate_header_or_extra_destination_header_rejected(self):
        for slot,headers in [('BUCKET_PRE',{'Authorization':'Bearer sbp_SYNTHETIC'}),
                             ('REST_CONFIG_PRE',{'apikey':'sb_secret_SYNTHETIC'}),
                             ('BUCKET_PRE',{'apikey':'sb_secret_SYNTHETIC','APIKEY':'sb_secret_SYNTHETIC'}),
                             ('BUCKET_PRE',{'apikey':'sb_secret_SYNTHETIC','Host':'other.invalid'})]:
            a=self.run_args(slot=slot,headers=headers)
            with self.subTest(slot=slot), self.assertRaises(ValueError):adapter.observe(**a)
            self.assertEqual(a['connection'].calls,[])

    def test_used_slot_cannot_be_resent_when_durable_recorder_denies(self):
        used=set()
        def once(sha,slot,args):
            if slot in used:return False
            used.add(slot);return True
        with patch.object(adapter,'observe_bucket_read',return_value={'transport':{},'bucket_error':None}) as observer:
            adapter.observe(**self.run_args(record_intent=once))
            with self.assertRaises(ValueError):adapter.observe(**self.run_args(record_intent=once))
        self.assertEqual(observer.call_count,1)

    def test_real_existing_observer_and_bucket_parser_on_new_synthetic_response(self):
        for raw,missing in [({'code':'NoSuchBucket','statusCode':404,'message':'SYNTHETIC_PRIVATE_BODY'},True),
                            ({'message':'SYNTHETIC_PRIVATE_BODY'},False)]:
            class Response:
                status=400
                def __init__(self):self.body=io.BytesIO(json.dumps(raw).encode())
                def getheader(self,name,default=None):return 'application/json' if name.lower()=='content-type' else default
                def read(self,n):return self.body.read(n)
            class Wire(Connection):
                def request(self,method,path,body,headers):self.calls.append((method,path))
                def getresponse(self):return Response()
                def close(self):self.calls.append('closed')
            c=Wire();r=adapter.observe(**self.run_args(connection=c))
            self.assertEqual(r['D2_missing_bucket_prerequisite'],missing)
            self.assertEqual(c.calls[0],'connect');self.assertEqual(c.calls[-1],'closed')
            self.assertNotIn('SYNTHETIC_PRIVATE_BODY',json.dumps(r))
            self.assertFalse(r['existing_observation']['transport']['diagnostic']['accepted'])


if __name__=='__main__':unittest.main(verbosity=2)
