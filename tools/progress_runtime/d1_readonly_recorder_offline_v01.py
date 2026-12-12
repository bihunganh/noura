"""Bounded RAM-only MCP decoding + honest partial observations. OFFLINE ONLY.

No request transport, real grant/claim access, provider key reader or writer.
Synthetic stream HMAC is a test integrity boundary, not runtime authorization.
"""
from copy import deepcopy
import hashlib
import hmac
import json
from pathlib import Path
import re
import tempfile

import d1_readonly_preflight_offline_v01 as preflight

LIMIT = 2097152
CHUNK = 32768
SYNTHETIC_KEY = b'SYNTHETIC_READONLY_TEST_SEAL_ONLY'
MUTATIONS = {'APPLY_DENY','APPLY_RPC','BUCKET_CREATE'}
READ_SLOTS = {'PROJECT_PRE','PROJECT_POST','NAMESPACE_PRE','NAMESPACE_READY','NAMESPACE_POST',
    'AUDIT_PRE','AUDIT_READY','AUDIT_DENY','AUDIT_RPC','AUDIT_POST','REST_CONFIG_PRE',
    'STORAGE_CONFIG_PRE','BUCKET_PRE','BUCKET_VERIFY','REST_CONFIG_POST',
    'STORAGE_CONFIG_POST','BUCKET_POST'}
need = preflight.need


class Rejected(Exception):
    def __str__(self):
        return 'OFFLINE_RECORDER_REJECTED_NO_REPLAY'


def require(value):
    if not value:
        raise Rejected()


def strict_json(data):
    def pairs(items):
        value={}
        for key,item in items:
            require(key not in value)
            value[key]=item
        return value
    try:
        return json.loads(data,object_pairs_hook=pairs,
                          parse_constant=lambda _: (_ for _ in ()).throw(Rejected()))
    except Exception:
        raise Rejected() from None


def unwrap(value):
    require(len(preflight.canonical(value))<=LIMIT)
    for _ in range(12):
        if type(value) is str:
            try:
                value=strict_json(value)
            except Rejected:
                match=re.search(r'<untrusted-data-[^>]+>\s*\n(\[[\s\S]*?)\s*\n</untrusted-data-[^>]+>',value)
                require(match is not None)
                value=strict_json(match[1])
        elif type(value) is dict and 'content' in value:
            require(not value.get('isError') and type(value['content']) is list)
            require(value['content'] and all(type(x) is dict and x.get('type')=='text'
                                            and type(x.get('text')) is str for x in value['content']))
            value='\n'.join(x['text'] for x in value['content'])
        elif type(value) is dict and type(value.get('result')) is str:
            value=value['result']
        else:
            return value
    raise Rejected()


class MemoryEnvelope:
    """Exact length/digest/sequence/HMAC, one finish; never writes a raw file."""
    def __init__(self,binding,total_bytes,sha256,key=SYNTHETIC_KEY):
        require(type(binding) is dict and set(binding)=={'kind','run','slot','request_sha256'})
        require(binding['kind']=='SYNTHETIC_READONLY_RECORDING' and binding['run'].startswith('SYNTHETIC-'))
        require(binding['slot'] in READ_SLOTS and re.fullmatch('[0-9a-f]{64}',binding['request_sha256']) is not None)
        require(type(total_bytes) is int and 0<total_bytes<=LIMIT)
        require(type(sha256) is str and re.fullmatch('[0-9a-f]{64}',sha256) is not None)
        require(key==SYNTHETIC_KEY)
        self.binding=deepcopy(binding);self.total=total_bytes;self.sha=sha256
        self.key=key;self.data=bytearray();self.sequence=0;self.done=False;self.failed=False

    def frame(self,sequence,data):
        require(type(sequence) is int and type(data) is bytes and 0<len(data)<=CHUNK)
        body={'binding':self.binding,'sequence':sequence,'length':len(data),
              'chunk_sha256':hashlib.sha256(data).hexdigest()}
        seal=hmac.new(self.key,preflight.canonical(body),'sha256').hexdigest()
        return {'body':deepcopy(body),'seal':seal}

    def append(self,packet,data):
        try:
            require(not self.done and not self.failed)
            require(type(packet) is dict and set(packet)=={'body','seal'})
            require(type(data) is bytes and 0<len(data)<=CHUNK)
            expected=self.frame(self.sequence,data)
            require(preflight.same(packet['body'],expected['body']) and type(packet['seal']) is str
                    and hmac.compare_digest(packet['seal'],expected['seal']))
            require(len(self.data)+len(data)<=self.total)
            self.data.extend(data);self.sequence+=1
        except Exception:
            self.failed=True;self.data.clear()
            raise Rejected() from None

    def finish(self):
        try:
            require(not self.done and not self.failed and len(self.data)==self.total)
            require(hashlib.sha256(self.data).hexdigest()==self.sha)
            value=strict_json(bytes(self.data).decode('utf-8'))
            self.done=True
            return value
        except Exception:
            self.failed=True
            raise Rejected() from None
        finally:
            self.data.clear()


class ObservationRecorder:
    """Synthetic read receipts; no execute/dispatch API and no real claim reuse."""
    def __init__(self,run):
        require(type(run) is str and re.fullmatch(r'SYNTHETIC-[A-Za-z0-9_-]{1,80}',run) is not None)
        self.run=run;self._reserved={};self._records={}

    def reserve(self,slot,request_sha256):
        require(slot in READ_SLOTS and slot not in self._reserved)
        require(type(request_sha256) is str and re.fullmatch('[0-9a-f]{64}',request_sha256) is not None)
        self._reserved[slot]=request_sha256
        return {'kind':'SYNTHETIC_READONLY_RECORDING','run':self.run,'slot':slot,'request_sha256':request_sha256}

    def _record(self,slot,status,summary,observation_sha256=None):
        require(slot in self._reserved and slot not in self._records)
        entry={'slot':slot,'request_sha256':self._reserved[slot],'status':status,
               'summary':deepcopy(summary),'observation_sha256':observation_sha256,
               'raw_retained':False,'mutation_permitted':False,'deployment_pass':False}
        self._records[slot]=entry
        return deepcopy(entry)

    def failure(self,slot,code):
        require(code in {'SQL_PERMISSION_DENIED','OBSERVATION_INVALID','CHANNEL_MISSING_OR_INVALID',
                         'ENVELOPE_REJECTED','OUTCOME_UNAVAILABLE'})
        return self._record(slot,'REJECTED_'+code,{'code':code})

    def namespace(self,slot,value,*,stage=0,at=None):
        require(slot.startswith('NAMESPACE'))
        try:
            require(len(preflight.canonical(value))<=LIMIT)
            summary=preflight.namespace_observation(value,stage=stage,at=at)
        except Exception:
            return self.failure(slot,'OBSERVATION_INVALID')
        status='OBSERVED'
        if slot.endswith('POST'):
            prior=self._records.get('NAMESPACE_PRE')
            if prior is None or prior['status']!='OBSERVED':
                status='OBSERVED_NO_PRE_BASELINE'
            elif prior['summary']['namespace_sha256']!=summary['namespace_sha256']:
                status='OBSERVED_PARITY_MISMATCH'
        return self._record(slot,status,summary,preflight.digest(value))

    def audit(self,slot,value,blueprint,*,at=None):
        require(slot.startswith('AUDIT'))
        try:
            require(len(preflight.canonical(value))<=LIMIT)
            full=preflight.audit_observation(value,blueprint,at=at)
        except Exception:
            return self.failure(slot,'OBSERVATION_INVALID')
        # Inventory consists of identities/digests, never definitions or GUC values.
        summary={k:v for k,v in full.items() if k not in {'full_catalog_sha256'}}
        status='OBSERVED'
        if slot.endswith('POST'):
            prior=self._records.get('AUDIT_PRE')
            if prior is None or prior['status']!='OBSERVED':
                status='OBSERVED_NO_PRE_BASELINE'
            elif any(prior['summary'][k]!=summary[k] for k in ('inventory_sha256','invariant_sha256')):
                status='OBSERVED_PARITY_MISMATCH'
        return self._record(slot,status,summary,preflight.digest(value))

    def http(self,slot,result):
        require(slot.startswith(('REST_CONFIG','STORAGE_CONFIG','BUCKET')) and slot not in MUTATIONS)
        if result is None:
            return self.failure(slot,'CHANNEL_MISSING_OR_INVALID')
        try:
            require(len(preflight.canonical(result))<=LIMIT)
            from d1_https_diagnostic_v03 import validate_result
            validate_result(slot,result,'SIMULATED')
            diagnostic=result['diagnostic'];summary=result['summary']
        except Exception:
            return self.failure(slot,'OBSERVATION_INVALID')
        if not diagnostic['accepted']:
            return self._record(slot,'OBSERVED_HTTP_REJECTED',
                {'status':diagnostic['status'],'diagnostic_code':diagnostic['code'],
                 'response_received':diagnostic['response_received']},preflight.digest(result))
        status='OBSERVED'
        if slot.endswith('POST') and slot.startswith(('REST_','STORAGE_')):
            prior=self._records.get(slot.replace('_POST','_PRE'))
            if prior is None or prior['status']!='OBSERVED':
                status='OBSERVED_NO_PRE_BASELINE'
            elif not preflight.same(prior['summary'],summary):
                status='OBSERVED_PARITY_MISMATCH'
        return self._record(slot,status,summary,preflight.digest(result))

    def records(self):
        return deepcopy(self._records)

    def assessment(self):
        incomplete=set(self._reserved)!=set(self._records)
        problems=incomplete or any(x['status']!='OBSERVED' for x in self._records.values())
        return {'kind':'OFFLINE_READONLY_RECORDER_ASSESSMENT_V01',
                'status':'PARTIAL_OBSERVATIONS_NO_DEPLOYMENT' if problems else 'OFFLINE_OBSERVATIONS_NOT_DEPLOYMENT',
                'run':self.run,'reserved':len(self._reserved),'observed':len(self._records),
                'remote_requests':0,'mutation_permitted':False,'deployment_pass':False,
                'Flutter_write_gate':False,'M3':'PARTIAL','automatic_retry':False,'records':self.records()}

    def persist_synthetic(self,directory):
        directory=Path(directory).resolve(strict=True)
        require(directory.parent==Path(tempfile.gettempdir()).resolve()
                and directory.name.startswith('noura-d1-readonly-SYNTHETIC-'))
        path=directory/'recorder-summary.json'
        with path.open('xb') as out:
            out.write(preflight.canonical(self.assessment()))
        return path


if __name__=='__main__':
    print('{"status":"OFFLINE_ONLY_NO_DISPATCH","DEV_calls":0,"mutation_permitted":false}')
