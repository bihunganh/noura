"""One fixed bucket GET after separate owner start + scoped metadata admission.
No controller/IPC, Auth, SQL, bucket/object writes, retries or key persistence.
"""
import argparse
from datetime import datetime, timezone
import getpass
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import ssl
import sys
import threading
import uuid

from d1_bucket_error_codec_offline_v01 import observe_bucket_error

ROOT=Path(__file__).resolve().parents[2]
REF='wuhxwgbhioooibquvbrt'
HOST=REF+'.supabase.co'
PATH='/storage/v1/bucket/progress-private'
FILES={'tools/progress_runtime/progress_bucket_read_once.py','tools/progress_runtime/d1_bucket_error_codec_offline_v01.py'}
class Stop(Exception):
    def __init__(self,code):self.code=code;super().__init__('BUCKET_READ_STOPPED_REDACTED')
def need(value,code='LOCAL_CHECK_REJECTED'):
    if not value:raise Stop(code)
def sha(path):return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def check_package(path):
    m=json.loads(Path(path).read_text(encoding='utf-8'))
    need(m['kind']=='NOURA_BUCKET_ERROR_READ_ONLY_PACKET' and str(uuid.UUID(m['run_id']))==m['run_id'])
    need(m['target']=={'project_ref':REF,'project_name':'noura-dev','host':HOST,'method':'GET','path':PATH})
    need(m['max_requests']=={'scoped_get_project':1,'storage_bucket_GET':1,'total':2})
    need(m['requires_separate_owner_start'] is True and m['live_start_authorized'] is False)
    need(m['mutations_allowed'] is False and m['Auth_allowed'] is False and m['automatic_retry'] is False)
    need(set(m['inputs_sha256'])==FILES and all(sha(ROOT/p)==h for p,h in m['inputs_sha256'].items()),'SOURCE_PIN_MISMATCH')
    return m
def check_admission(path,manifest_path,m):
    a=json.loads(Path(path).read_text(encoding='utf-8'))
    need(set(a)=={'kind','owner_approved','run_id','manifest_sha256','project_ref','project_name','project_status','metadata_requests_used','observed_at_host_utc'})
    need(a['kind']=='NOURA_BUCKET_READ_METADATA_ADMISSION' and a['owner_approved'] is True,'START_NOT_APPROVED')
    need(a['run_id']==m['run_id'] and a['manifest_sha256']==sha(manifest_path))
    need(a['project_ref']==REF and a['project_name']=='noura-dev' and a['project_status']=='ACTIVE_HEALTHY' and type(a['metadata_requests_used']) is int and a['metadata_requests_used']==1)
    seen=datetime.fromisoformat(a['observed_at_host_utc']);need(seen.utcoffset() is not None)
    age=(datetime.now(timezone.utc)-seen).total_seconds();need(0<=age<=300,'METADATA_NOT_FRESH')
    return a
def write_once(path,value):
    with Path(path).open('x',encoding='utf-8',newline='\n') as output:
        json.dump(value,output,sort_keys=True,separators=(',',':'));output.write('\n');output.flush();os.fsync(output.fileno())
def perform(m,manifest_hash,key,run_root,*,connection_factory=None):
    # Local input rejection precedes claim/send. No whitespace/token rewriting.
    need(type(key) is str and re.fullmatch(r'sb_secret_[A-Za-z0-9_-]{16,8000}',key) is not None,'KEY_INPUT_REJECTED_NO_SEND')
    run_root=Path(run_root);run_root.mkdir(parents=True,exist_ok=True)
    claim=run_root/'read.claim.json';result_file=run_root/'read.result.json'
    try:write_once(claim,{'kind':'ONE_BUCKET_GET_INTENT','run_id':m['run_id'],'manifest_sha256':manifest_hash,'method':'GET','host':HOST,'path':PATH,'pid':os.getpid(),'automatic_retry':False})
    except FileExistsError:raise Stop('RUN_ALREADY_CONSUMED') from None
    result={'kind':'NOURA_BUCKET_READ_ONLY_OBSERVATION','run_id':m['run_id'],'http_status':None,'request_intent':False,'response_received':False,'projection':None,'transport':'NOT_OBSERVED','close':'NOT_OPENED','automatic_retry':False,'deployment_allowed':False,'Auth_SQL_Storage_mutations':0,'raw_body_retained':False}
    connection=None;headers={'apikey':key,'accept':'application/json','accept-encoding':'identity','cache-control':'no-store'}
    try:
        connection=(connection_factory() if connection_factory else http.client.HTTPSConnection(HOST,timeout=15,context=ssl.create_default_context()))
        result['request_intent']=True
        connection.request('GET',PATH,body=None,headers=headers)
        response=connection.getresponse();result['response_received']=True
        need(type(response.status) is int and 100<=response.status<=599)
        result['http_status']=response.status
        # Purpose is error projection only. A200 is not configuration/permission
        # proof: do not read/log the successful bucket body or promote deployment.
        if response.status>=300:result['projection']=observe_bucket_error(response,'BUCKET_PRE').record()
        result['transport']='HTTP_OBSERVED'
    except Exception:
        result['transport']='NETWORK_OR_PROTOCOL_UNRESOLVED' if not result['response_received'] else 'HTTP_OBSERVED_DETAIL_UNRESOLVED'
    finally:
        headers.clear();key=None
        if connection is not None:
            try:connection.close();result['close']='CLOSED'
            except Exception:result['close']='CLOSE_FAILED'
    write_once(result_file,result)
    return result
def main():
    parser=argparse.ArgumentParser(description='Read-only bucket diagnostic; private console only.')
    mode=parser.add_mutually_exclusive_group(required=True);mode.add_argument('--check',type=Path);mode.add_argument('--run',type=Path)
    parser.add_argument('--admission',type=Path);args=parser.parse_args()
    path=args.check or args.run;m=check_package(path)
    if args.check:
        print('BUCKET_READ_PACKAGE_MATCH_NO_DEV');return 0
    need(args.admission is not None,'METADATA_ADMISSION_REQUIRED')
    check_admission(args.admission,path,m)
    need(os.name=='nt' and sys.stdin.isatty(),'PRIVATE_WINDOWS_CONSOLE_REQUIRED')
    key=getpass.getpass('noura-dev Storage secret (sb_secret_, hidden; NOT Management PAT): ')
    try:
        check_package(path);check_admission(args.admission,path,m)
        local=Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-bucket-read-only'
        run_root=local/m['run_id'];need(run_root.resolve().parent==local.resolve())
        # Begins AFTER private input/admission. A wedged DNS/TLS/header read may
        # otherwise exceed per-socket timeout. Hard stop preserves claim; absent
        # result is unresolved, never permission to replay. No controller/IPC.
        watchdog=threading.Timer(30,lambda:os._exit(3));watchdog.daemon=True;watchdog.start()
        try:result=perform(m,sha(path),key,run_root)
        finally:watchdog.cancel()
        print('BUCKET READ finished; claim consumed. Do NOT rerun. Return to Codex for sanitized result.')
        return 0 if result['response_received'] else 1
    finally:key=None
if __name__=='__main__':
    try:raise SystemExit(main())
    except (KeyboardInterrupt,EOFError):print('BUCKET_READ_CANCELED_NO_AUTOMATIC_RETRY');raise SystemExit(2)
    except Stop as error:print(error.code);raise SystemExit(2)
    except Exception:print('BUCKET_READ_STOPPED_REDACTED_NO_AUTOMATIC_RETRY');raise SystemExit(2)
