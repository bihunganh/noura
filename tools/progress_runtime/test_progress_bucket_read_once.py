"""Synthetic fake connection only; sockets/DNS are prohibited."""
from datetime import datetime,timezone,timedelta
import hashlib,json
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch
import progress_bucket_read_once as reader

class Connection:
    def __init__(self,body=b'{"code":"NoSuchBucket","statusCode":404}',status=400):self.body=body;self.status=status;self.sent=0;self.closed=False
    def request(self,method,path,body,headers):
        assert method=='GET' and path==reader.PATH and body is None
        assert headers['apikey']=='sb_secret_'+'s'*32
        self.sent+=1
    def getresponse(self):return self
    def getheader(self,name,default=''):return 'application/json' if name=='Content-Type' else default
    def read(self,n):value,self.body=self.body[:n],self.body[n:];return value
    def close(self):self.closed=True

class Tests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='noura-bucket-read-SYNTHETIC-');self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)
        for name in ('socket','create_connection','getaddrinfo'):
            blocked=patch.object(socket,name,side_effect=AssertionError('NETWORK_FORBIDDEN'));blocked.start();self.addCleanup(blocked.stop)
        self.m={'run_id':'00000000-0000-0000-0000-000000000001'}
    def run_read(self,c,key='sb_secret_'+'s'*32):return reader.perform(self.m,'a'*64,key,self.root,connection_factory=lambda:c)
    def test_claim_before_exact_one_GET_and_filtered400(self):
        c=Connection();original=c.request
        def send(*args,**kwargs):self.assertTrue((self.root/'read.claim.json').is_file());original(*args,**kwargs)
        c.request=send;value=self.run_read(c)
        self.assertEqual((value['http_status'],value['projection']['semantic_status']),(400,404));self.assertTrue(value['projection']['absence_signal']);self.assertFalse(value['deployment_allowed']);self.assertEqual(c.sent,1);self.assertTrue(c.closed)
        self.assertNotIn('sb_secret_', ''.join(p.read_text() for p in self.root.iterdir()))
    def test_consumed_run_cannot_replay(self):
        c=Connection();self.run_read(c)
        with self.assertRaises(reader.Stop):self.run_read(c)
        self.assertEqual(c.sent,1)
    def test_invalid_key_is_local_no_send_no_claim(self):
        for key in ('sbp_WRONG_KIND','sb_secret_…','sb_secret_'+'s'*32+'\n'):
            c=Connection()
            with self.assertRaises(reader.Stop):self.run_read(c,key)
            self.assertEqual(c.sent,0);self.assertFalse((self.root/'read.claim.json').exists())
    def test_error_body_message_not_retained(self):
        value=self.run_read(Connection(b'{"code":"InvalidJWT","statusCode":401,"message":"PRIVATE_SYNTHETIC_TEXT"}'))
        self.assertEqual(value['projection']['error_code'],'InvalidJWT');self.assertFalse(value['projection']['absence_signal'])
        self.assertNotIn('PRIVATE_SYNTHETIC_TEXT',json.dumps(value))
    def test200_does_not_read_body_or_claim_configuration(self):
        c=Connection(b'PRIVATE_BUCKET_METADATA',200)
        c.read=lambda _:self.fail('200 body must not be retained')
        value=self.run_read(c);self.assertEqual(value['http_status'],200);self.assertIsNone(value['projection']);self.assertFalse(value['deployment_allowed'])
    def test_transport_unknown_consumes_claim_no_retry_no_exception_text(self):
        c=Connection()
        def broken():raise RuntimeError('PRIVATE_SYNTHETIC_TEXT')
        c.getresponse=broken;value=self.run_read(c);self.assertEqual(c.sent,1);self.assertEqual(value['transport'],'NETWORK_OR_PROTOCOL_UNRESOLVED');self.assertNotIn('PRIVATE_SYNTHETIC_TEXT',json.dumps(value));self.assertTrue((self.root/'read.claim.json').exists())
    def test_fresh_metadata_and_expiry_are_checked_without_any_input(self):
        p=self.root/'manifest.json';p.write_text('{}')
        a={'kind':'NOURA_BUCKET_READ_METADATA_ADMISSION','owner_approved':True,'run_id':self.m['run_id'],'manifest_sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'project_ref':reader.REF,'project_name':'noura-dev','project_status':'ACTIVE_HEALTHY','metadata_requests_used':1,'observed_at_host_utc':datetime.now(timezone.utc).isoformat()}
        ap=self.root/'admission.json';ap.write_text(json.dumps(a));reader.check_admission(ap,p,self.m)
        a['observed_at_host_utc']=(datetime.now(timezone.utc)-timedelta(minutes=6)).isoformat();ap.write_text(json.dumps(a))
        with self.assertRaises(reader.Stop):reader.check_admission(ap,p,self.m)

if __name__=='__main__':unittest.main(verbosity=2)
