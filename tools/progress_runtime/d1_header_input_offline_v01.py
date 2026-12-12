"""Credential/header validation only; no socket, secret lookup or prompt."""
import argparse
import http.client
from pathlib import Path

import d1_deployment_v04 as frozen

s=frozen.s;ROOT=frozen.ROOT
CAPSULE=ROOT/'docs/m3/PROGRESS_M3_D1_INPUT_STAGE_V01_SOURCE_CAPSULE_20261208.json'
INPUTS={'tools/progress_runtime/d1_header_input_offline_v01.py',
 'tools/progress_runtime/d1_input_stage_offline_v01.py',
 'tools/progress_runtime/test_d1_header_input_offline_v01.py',
 'tools/progress_runtime/test_d1_input_stage_offline_v01.py',
 'docs/m3/PROGRESS_M3_D1_INPUT_STAGE_V01_CONTRACT_20261208.txt'}
CODES={'INPUT_VALID_HEADER_SERIALIZABLE','KEYSET_INVALID','VALUE_NOT_TEXT','VALUE_EMPTY',
 'VALUE_TOO_LARGE','NON_ASCII','CONTROL_CHARACTER','WHITESPACE','PREFIX_MISMATCH',
 'LITERAL_PLACEHOLDER','HEADER_ENCODING_FAILURE','HEADER_VALUE_REJECTED','HEADER_CLIENT_FAILURE'}
FIELDS={'NONE','MANAGEMENT','STORAGE'}


class SafeError(Exception):
    def __init__(self):super().__init__('D1_INPUT_STAGE_REJECTED_REDACTED')


def need(value):
    if not value:raise SafeError()


def verdict(code,field='NONE'):
    need(code in CODES and field in FIELDS)
    need(field=='NONE' if code in ('KEYSET_INVALID','INPUT_VALID_HEADER_SERIALIZABLE') else field in ('MANAGEMENT','STORAGE'))
    return {'kind':'D1_HEADER_INPUT_CHECK_OFFLINE_V01','code':code,'field':field,
      'accepted':code=='INPUT_VALID_HEADER_SERIALIZABLE','provider_verified':False,
      'live_allowed':False,'mutation_permitted':False,'raw_retained':False,'runtime_gate':False}


def encode(value):
    need(type(value) is dict and set(value)==set(verdict('KEYSET_INVALID')))
    need(type(value['code']) is str and type(value['field']) is str)
    for name in ('accepted','provider_verified','live_allowed','mutation_permitted','raw_retained','runtime_gate'):need(type(value[name]) is bool)
    need(value==verdict(value['code'],value['field']))
    return s.canonical(value)


def check_keys(keys):
    """Never trim/normalize values or guess provider token grammar."""
    if type(keys) is not dict or set(keys)!={'management','storage'}:return verdict('KEYSET_INVALID')
    for name,prefix,field in [('management','sbp_','MANAGEMENT'),('storage','sb_secret_','STORAGE')]:
        value=keys[name]
        if type(value) is not str:return verdict('VALUE_NOT_TEXT',field)
        if not value:return verdict('VALUE_EMPTY',field)
        if len(value)>4096:return verdict('VALUE_TOO_LARGE',field)
        if not value.isascii():return verdict('NON_ASCII',field)
        if any(ord(c)<32 or ord(c)==127 for c in value):return verdict('CONTROL_CHARACTER',field)
        if any(c.isspace() for c in value):return verdict('WHITESPACE',field)
        if not value.startswith(prefix):return verdict('PREFIX_MISMATCH',field)
        if value in (prefix+'...',prefix+'xxx'):return verdict('LITERAL_PLACEHOLDER',field)
        connection=None
        try:
            # Buffer serialization only. No endheaders(), request(), connect(), send().
            connection=http.client.HTTPConnection(frozen.wire.MGMT if name=='management' else frozen.wire.STORAGE)
            connection.putrequest('GET','/',skip_host=True,skip_accept_encoding=True)
            connection.putheader('Authorization' if name=='management' else 'apikey',
                'Bearer '+value if name=='management' else value)
        except UnicodeEncodeError:return verdict('HEADER_ENCODING_FAILURE',field)
        except ValueError:return verdict('HEADER_VALUE_REJECTED',field)
        except Exception:return verdict('HEADER_CLIENT_FAILURE',field)
        finally:
            if connection is not None:
                # Drop references; Python immutable buffers are not guaranteed wiped.
                try:connection._buffer.clear();connection.close()
                except Exception:pass
    return verdict('INPUT_VALID_HEADER_SERIALIZABLE')


def classify_request_error(error,phase):
    """Fixed codes by exception class/phase only; never error text/attributes."""
    phase=phase if type(phase) is str and phase in frozen.diagnostic.PHASES else 'UNKNOWN'
    if phase=='REQUEST' and isinstance(error,UnicodeEncodeError):code='HEADER_ENCODING_FAILURE'
    elif phase=='REQUEST' and isinstance(error,http.client.InvalidURL):code='REQUEST_TARGET_REJECTED'
    elif phase=='REQUEST' and isinstance(error,http.client.CannotSendRequest):code='REQUEST_STATE_REJECTED'
    elif phase=='REQUEST' and isinstance(error,ValueError):code='REQUEST_VALUE_REJECTED'
    elif phase=='REQUEST' and isinstance(error,TypeError):code='REQUEST_TYPE_REJECTED'
    else:code=frozen.diagnostic.exception_code(error)
    return {'kind':'D1_CLIENT_EXCEPTION_CLASS_OFFLINE_V01','phase':phase,'code':code,
      'original_v04_cause_proven':False,'provider_verified':False,'raw_retained':False,
      'live_allowed':False,'mutation_permitted':False,'runtime_gate':False}


def check_sources():
    frozen.check_package();c=s.read(CAPSULE)
    need(c['kind']=='NOURA_D1_INPUT_STAGE_V01_OFFLINE_CAPSULE' and c['live_allowed'] is False)
    need(c['runtime_gate'] is False and c['input_collection_approved'] is False)
    need(c['new_input_timing_policy_status']=='PROPOSED_NOT_LIVE_APPROVED')
    need(set(c['source_sha256'])==INPUTS and len(c['protected_source_sha256'])==752)
    need(INPUTS.isdisjoint(c['protected_source_sha256']))
    for rel,h in {**c['source_sha256'],**c['protected_source_sha256']}.items():
        path=(ROOT/rel).resolve();need(path.is_relative_to(ROOT.resolve()) and s.digest(path)==h)
    receipt=s.read(ROOT/'docs/m3/PROGRESS_M3_D1_V04_RESULT_20261208.receipt.json');run=Path(receipt['run_root'])
    need(Path(c['D1v04_run_root'])==run)
    need(len(receipt['root_file_sha256'])==46 and c['D1v04_run_files_sha256']==receipt['root_file_sha256'])
    need({x.relative_to(run).as_posix():s.digest(x) for x in run.rglob('*') if x.is_file()}==receipt['root_file_sha256'])
    need(s.digest(frozen.permit_path(s.read(frozen.PACKAGE)))==receipt['authorization_sha256'])
    return c


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'D1_INPUT_STAGE_INPUT_REJECTED_REDACTED\n')
    parser=Quiet();parser.add_argument('--check',action='store_true');parser.parse_args(argv)
    try:
        check_sources();print(s.canonical({'status':'OFFLINE_SOURCE_CHECK_PASS','live_allowed':False,'DEV_calls':0}).decode());return 0
    except Exception:print('D1_INPUT_STAGE_SOURCE_STOP_REDACTED');return 2


if __name__=='__main__':raise SystemExit(main())
