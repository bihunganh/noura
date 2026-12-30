"""Actual hidden synthetic worker process linked to the readonly Session.

Pipes carry control/sanitized observations only. Credentials are manufactured
inside the child, never argv/env/IPC/files. No real-input/live CLI exists.
"""
from datetime import timedelta
import argparse
import hashlib
import hmac
import os
from pathlib import Path
import queue
import re
import struct
import subprocess
import sys
import tempfile
import threading

sys.path.insert(0,str(Path(__file__).resolve().parent))
import d1_integration_offline_v01 as integrated
import d1_migration_permission_offline_v01 as migration
from d1_key_worker_offline_v01 import KeyWorker,FLAGS,HTTP_SLOTS,TERMINAL,utcnow

ROOT=integrated.ROOT
CAPSULE=ROOT/'docs/m3/PROGRESS_M3_D1_WORKER_MIGRATION_OFFLINE_V01_CAPSULE_20261209.json'
SCOPE=ROOT/'docs/m3/PROGRESS_M3_D1_WORKER_MIGRATION_OFFLINE_V01_SCOPE_20261209.json'
PREFIX='noura-d1-worker-SYNTHETIC-'
need=integrated.need
read=integrated.read
sha=integrated.sha
canonical=integrated.observer.canonical
digest=integrated.observer.digest
LIMIT=integrated.recording.LIMIT


class AckLost(Exception):pass


def scope_proposal():
    return {'kind':'NOURA_WORKER_MIGRATION_OFFLINE_V01_SCOPE','date':'2026-12-09',
        'live_allowed':False,'owner_start_approved':False,'real_key_entry_approved':False,
        'Flutter_write_gate':False,'M3':'PARTIAL','DEV_request_budget':0,
        'target_expected_not_freshly_observed':integrated.observer.PROJECT,
        'integration_manifest_sha256':sha(integrated.MANIFEST),
        'timing_reference_unchanged':integrated.read(integrated.PREDECESSOR)['timing_policy'],
        'migration_proposals':[migration.migration_proposal(x) for x in ('APPLY_DENY','APPLY_RPC')],
        'migration_dispatch_implemented':False,'direct_SQL_fallback':False,
        'real_reader_entrypoint':'ABSENT_NO_LIVE_MODE',
        'worker_reader_adapter':'INJECTED_CALLBACK_UNIT_TESTS_ONLY',
        'process_collection':'FIXED_SYNTHETIC_CHILD_VALUES_ONLY',
        'durable_outcome':'SYNTHETIC_SANITIZED_SEALED_BEFORE_ACK_NO_HTTP_REPLAY',
        'authority':'SYNTHETIC_ONLY_NOT_A_START_PACKET'}


def check_package():
    c=read(CAPSULE)
    need(c['kind']=='NOURA_WORKER_MIGRATION_OFFLINE_V01_CAPSULE' and c['live_allowed'] is False)
    need(len(c['protected_source_sha256'])==879 and len(c['protected_external_sha256'])==288)
    need(set(c['source_sha256']).isdisjoint(c['protected_source_sha256']))
    for rel,expected in {**c['protected_source_sha256'],**c['source_sha256']}.items():
        path=(ROOT/rel).resolve(strict=True);need(path.is_relative_to(ROOT.resolve()) and sha(path)==expected)
    for path,expected in {**c['protected_external_sha256'],**c['toolchain_sha256']}.items():need(sha(path)==expected)
    origin=Path(c['original_repo'])
    for rel,expected in c['original_runtime_sha256'].items():need(sha(origin/rel)==expected)
    for repo,branch in [(ROOT,'feat/m3-completion-20261207'),(origin,'feat/ai-workflow-v2')]:
        for args,expected in [(['branch','--show-current'],branch),(['rev-parse','HEAD'],
            'baa327057527ba9c3648e0a270e02e3f05b132f7'),(['diff','--cached','--name-only'],'')]:
            need(subprocess.check_output(['git',*args],cwd=repo,stderr=subprocess.DEVNULL).decode().strip()==expected)
    need(integrated.observer.same(read(SCOPE),scope_proposal()))
    return c


def directory(path):
    path=Path(path).resolve(strict=True)
    need(path.is_dir() and path.parent==Path(tempfile.gettempdir()).resolve() and path.name.startswith(PREFIX))
    return path


def signed(body):return {'body':body,'seal':hmac.new(integrated.recording.SYNTHETIC_KEY,canonical(body),'sha256').hexdigest()}


def verified(packet):
    need(type(packet) is dict and set(packet)=={'body','seal'})
    need(type(packet['seal']) is str and hmac.compare_digest(packet['seal'],signed(packet['body'])['seal']))
    return packet['body']


def read_exact(stream,count):
    result=bytearray()
    while len(result)<count:
        chunk=stream.read(count-len(result))
        if not chunk:raise EOFError()
        result.extend(chunk)
    return bytes(result)


def read_frame(stream):
    length=struct.unpack('!I',read_exact(stream,4))[0];need(0<length<=LIMIT)
    return integrated.recording.strict_json(read_exact(stream,length).decode('utf-8'))


def write_frame(stream,value):
    data=canonical(value);need(0<len(data)<=LIMIT)
    stream.write(struct.pack('!I',len(data))+data);stream.flush()


def write_new(path,value):
    with Path(path).open('xb') as output:
        output.write(canonical(value));output.flush();os.fsync(output.fileno())


def recover(path,run,slot,request_sha256,metadata_sha256):
    path=directory(path);need(slot in HTTP_SLOTS)
    body=verified(read(path/('outcome-'+slot+'.json')))
    need(body['kind']=='NOURA_DURABLE_WORKER_OUTCOME_OFFLINE_V01' and body['run']==run
        and body['slot']==slot and body['request_sha256']==request_sha256
        and body['metadata_sha256']==metadata_sha256 and body['capsule_sha256']==sha(CAPSULE)
        and body['scope_sha256']==sha(SCOPE))
    need(all(body[k] is False for k in FLAGS))
    from d1_https_diagnostic_v03 import validate_result
    validate_result(slot,body['result'],'SIMULATED')
    return body


def serve():
    """Private synthetic child; stdout has framed safe data only, no prompts."""
    flow=None;parent=None;done=threading.Event()
    try:
        check_package();bootstrap=verified(read_frame(sys.stdin.buffer))
        need(type(bootstrap) is dict and set(bootstrap)=={'kind','run','root','parent_pid','capsule_sha256','scope_sha256','nonce'})
        need(bootstrap['kind']=='SYNTHETIC_WORKER_BOOTSTRAP_V01'
            and type(bootstrap['parent_pid']) is int and bootstrap['parent_pid']==os.getppid()
            and bootstrap['capsule_sha256']==sha(CAPSULE) and bootstrap['scope_sha256']==sha(SCOPE)
            and re.fullmatch('[0-9a-f]{32}',bootstrap['nonce']) is not None)
        root=directory(bootstrap['root'])
        from d1_two_phase_worker_v01 import ParentHandle
        parent=ParentHandle(os.getppid())
        flow=KeyWorker(bootstrap['run'],sha(CAPSULE),sha(SCOPE),parent_pid=os.getppid(),parent_alive=parent.alive)
        write_new(root/'synthetic-worker-start.json',{'kind':'SYNTHETIC_WORKER_STARTED_NOT_LIVE_CLAIM',
            'run':flow.run,'worker_pid':os.getpid(),'parent_pid':os.getppid(),'capsule_sha256':sha(CAPSULE),**FLAGS})
        def monitor():
            while not done.wait(0.1):
                if flow.poll() in TERMINAL:
                    flow.close();os._exit(74)
        threading.Thread(target=monitor,daemon=True).start()
        write_frame(sys.stdout.buffer,signed({'kind':'SYNTHETIC_WORKER_HELLO_V01','worker_pid':os.getpid(),
            'parent_pid':os.getppid(),'nonce':bootstrap['nonce'],**FLAGS}))
        sequence=0;nonces=set()
        while True:
            packet=verified(read_frame(sys.stdin.buffer))
            need(type(packet) is dict and set(packet)=={'kind','run','worker_pid','parent_pid','sequence','nonce','command','payload'})
            need(packet['kind']=='SYNTHETIC_WORKER_COMMAND_V01' and packet['run']==flow.run)
            need(type(packet['worker_pid']) is int and packet['worker_pid']==os.getpid()
                and type(packet['parent_pid']) is int and packet['parent_pid']==os.getppid())
            need(type(packet['sequence']) is int and packet['sequence']==sequence+1 and packet['sequence']<=256)
            need(type(packet['nonce']) is str and re.fullmatch('[0-9a-f]{32}',packet['nonce']) and packet['nonce'] not in nonces)
            command=packet['command'];payload=packet['payload'];need(type(payload) is dict)
            need(command in {'COLLECT_SYNTHETIC','STATUS','BIND_SYNTHETIC','HTTP_OBSERVATION','CLOSE'})
            sequence+=1;nonces.add(packet['nonce'])
            if command=='COLLECT_SYNTHETIC':need(not payload);result=flow.collect_synthetic()
            elif command=='STATUS':need(set(payload)=={'challenge'});result=flow.status(payload['challenge'])
            elif command=='BIND_SYNTHETIC':result=flow.bind(payload)
            elif command=='HTTP_OBSERVATION':
                need(set(payload)=={'slot','request_sha256','metadata_sha256'})
                slot=payload['slot'];need(slot in HTTP_SLOTS)
                check_package()  # One full flat source pass before synthetic handoff.
                write_new(root/('reserved-'+slot+'.json'),{'kind':'SYNTHETIC_WORKER_SLOT_CONSUMED',
                    'run':flow.run,**payload})
                result=flow.http_observation(slot,payload['request_sha256'],payload['metadata_sha256'])
                check_package()  # One after handoff; no cached authority/byte hashes.
                result={**result,'kind':'NOURA_DURABLE_WORKER_OUTCOME_OFFLINE_V01',
                    'capsule_sha256':sha(CAPSULE),'scope_sha256':sha(SCOPE)}
                write_new(root/('outcome-'+slot+'.json'),signed(result))  # fsync before ACK
                need(flow.poll()=='BOUND')
            else:
                need(not payload);done.set();result=flow.close()
            write_frame(sys.stdout.buffer,signed({'kind':'SYNTHETIC_WORKER_REPLY_V01','sequence':sequence,
                'request_sha256':digest(packet),'worker_pid':os.getpid(),'result':result}))
            if command=='CLOSE':return 0
    except EOFError:return 0
    except BaseException:
        # Never print exception text, request, credentials or partial child output.
        return 2
    finally:
        done.set()
        if flow is not None:flow.close()
        if parent is not None:parent.close()


class WorkerClient:
    def __init__(self,root,run):
        check_package();self.root=directory(root);self.run=run
        need(type(run) is str and re.fullmatch(r'SYNTHETIC-[A-Za-z0-9_-]{1,80}',run))
        need(not any(self.root.iterdir()))
        self._sequence=0;self._closed=False
        self.process=subprocess.Popen([sys.executable,'-I',str(Path(__file__).resolve()),'--serve-synthetic'],
            cwd=self.root,env=integrated.environment.safe_environment(),stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            nonce=os.urandom(16).hex()
            write_frame(self.process.stdin,signed({'kind':'SYNTHETIC_WORKER_BOOTSTRAP_V01','run':run,
                'root':str(self.root),'parent_pid':os.getpid(),'capsule_sha256':sha(CAPSULE),
                'scope_sha256':sha(SCOPE),'nonce':nonce}))
            hello=verified(self._read())
            need(hello['kind']=='SYNTHETIC_WORKER_HELLO_V01' and hello['nonce']==nonce
                 and hello['worker_pid']==self.process.pid and hello['parent_pid']==os.getpid())
        except BaseException:self.dispose();raise

    def _read(self):
        result=queue.Queue(maxsize=1)
        def receive():
            try:result.put((True,read_frame(self.process.stdout)))
            except BaseException:result.put((False,None))
        threading.Thread(target=receive,daemon=True).start()
        try:ok,value=result.get(timeout=30)
        except queue.Empty:self.dispose();raise integrated.recording.Rejected() from None
        need(ok);return value

    def exchange(self,command,payload=None,*,drop_ack=False):
        need(not self._closed);self._sequence+=1
        body={'kind':'SYNTHETIC_WORKER_COMMAND_V01','run':self.run,'worker_pid':self.process.pid,
            'parent_pid':os.getpid(),'sequence':self._sequence,'nonce':os.urandom(16).hex(),
            'command':command,'payload':{} if payload is None else payload}
        try:
            write_frame(self.process.stdin,signed(body));reply=verified(self._read())
            need(reply['kind']=='SYNTHETIC_WORKER_REPLY_V01' and reply['sequence']==self._sequence
                 and reply['request_sha256']==digest(body) and reply['worker_pid']==self.process.pid)
        except BaseException:self.dispose();raise
        if drop_ack:raise AckLost()
        return reply['result']

    def dispose(self):
        if self._closed:return
        self._closed=True
        try:
            self.process.stdin.close()
            try:self.process.wait(timeout=5)
            except subprocess.TimeoutExpired:self.process.kill();self.process.wait(timeout=5)
        finally:
            self.process.stdout.close()

    def close(self):
        if not self._closed:
            try:self.exchange('CLOSE')
            finally:self.dispose()


class LinkedSession:
    """MCP fixtures stay key-free; only HTTP simulation lives with child keys."""
    def __init__(self,root,run):
        self.session=integrated.Session(run);self.worker=WorkerClient(root,run);self.metadata_sha=None

    def metadata(self,slot,value):
        need(slot.startswith(('PROJECT','NAMESPACE','AUDIT')))
        request=self.session.request(slot);return self.session.feed_synthetic_response(request,value)

    def collect_synthetic(self):return self.worker.exchange('COLLECT_SYNTHETIC')

    def bind_synthetic(self):
        records=self.session.assessment()['records']
        need(all(records.get(x,{}).get('status')=='OBSERVED' for x in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE')))
        self.metadata_sha=digest({k:records[k] for k in ('PROJECT_PRE','NAMESPACE_PRE','AUDIT_PRE')})
        status=self.worker.exchange('STATUS',{'challenge':os.urandom(16).hex()});need(status['state']=='READY')
        now=utcnow();end=min(now+timedelta(seconds=1800),integrated.observer.stamp(status['input_expires_at']))
        admission={'kind':'SYNTHETIC_WORKER_ADMISSION_ONLY','run':status['run'],
            'capsule_sha256':sha(CAPSULE),'scope_sha256':sha(SCOPE),'parent_pid':os.getpid(),
            'worker_pid':self.worker.process.pid,'challenge':status['challenge'],'ready_sha256':digest(status),
            'metadata_sha256':self.metadata_sha,'metadata_observed_at':min(records[x]['summary']['observed_at'] for x in ('NAMESPACE_PRE','AUDIT_PRE')),
            'issued_at':now.isoformat(),'expires_at':end.isoformat(),'live_allowed':False}
        return self.worker.exchange('BIND_SYNTHETIC',admission)

    def http(self,slot,*,drop_ack=False):
        need(self.metadata_sha is not None)
        request=self.session.request(slot);request_sha=request['binding']['request_sha256']
        try:
            try:
                result=self.worker.exchange('HTTP_OBSERVATION',{'slot':slot,'request_sha256':request_sha,
                    'metadata_sha256':self.metadata_sha},drop_ack=drop_ack)
            except AckLost:result=recover(self.worker.root,self.worker.run,slot,request_sha,self.metadata_sha)
            need(result['run']==self.worker.run and result['slot']==slot and result['request_sha256']==request_sha
                 and result['metadata_sha256']==self.metadata_sha and all(result[x] is False for x in FLAGS))
        except BaseException:
            self.session.fail_pending('OUTCOME_UNAVAILABLE');raise
        return self.session.feed_synthetic_response(request,result['result'])

    def close(self):self.worker.close()


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'WORKER_LINK_OFFLINE_ARGUMENTS_REJECTED\n')
    parser=Quiet();parser.add_argument('--check',action='store_true');parser.add_argument('--serve-synthetic',action='store_true')
    args=parser.parse_args(argv)
    if args.serve_synthetic:return serve()
    if args.check:check_package()
    print('{"status":"WORKER_LINK_OFFLINE_ONLY","key_input":false,"DEV_calls":0,"mutation_permitted":false}')
    return 0


if __name__=='__main__':raise SystemExit(main())
