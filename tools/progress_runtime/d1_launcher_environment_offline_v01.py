"""Versioned Windows environment fix and hidden, credential-free local probe.

No provider input, live console, controller grant, network or deployment API.
The probe uses a NEW direct child of TEMP only; frozen launchers stay frozen.
"""
import hashlib
import json
import ntpath
import os
from pathlib import Path
import re
import subprocess
import tempfile
import uuid

from d1_readonly_recorder_offline_v01 import strict_json

WRAPPER = Path(__file__).with_name('d1_console_probe_offline_v01.ps1')
PREFIX = 'noura-d1-integrated-SYNTHETIC-'
ALLOWED = ('SystemDrive','SystemRoot','WINDIR','TEMP','TMP','PATH','PATHEXT',
           'LOCALAPPDATA','APPDATA','USERPROFILE','HOMEDRIVE','HOMEPATH','COMSPEC',
           'ProgramData','ProgramFiles','ProgramFiles(x86)','ProgramW6432',
           'CommonProgramFiles','CommonProgramFiles(x86)','CommonProgramW6432','PSModulePath')


class Rejected(Exception):
    def __str__(self):
        return 'OFFLINE_LAUNCH_PROBE_REJECTED_NO_RETRY'


def need(condition):
    if not condition:
        raise Rejected()


def safe_environment(source=None):
    """Windows case-insensitive allowlist; don't forward credential/proxy flags.

    Missing SystemDrive can be derived ONLY from an absolute trusted SystemRoot.
    Conflicting duplicate casing or inconsistent roots fail before process start.
    All edits are to the returned child mapping, never os.environ/registry.
    """
    source = os.environ if source is None else source
    selected = {}
    for key,value in source.items():
        if type(key) is str and key.upper() in {x.upper() for x in ALLOWED}:
            need(type(value) is str and bool(value) and not any(c in value for c in '\x00\r\n'))
            upper = key.upper()
            need(upper not in selected or selected[upper]==value)
            selected[upper] = value
    def absolute(value):
        return bool(re.fullmatch(r'[A-Za-z]:',ntpath.splitdrive(value)[0])) and ntpath.isabs(value) and '%' not in value
    root = selected.get('SYSTEMROOT','')
    need(absolute(root))
    drive = selected.get('SYSTEMDRIVE',ntpath.splitdrive(root)[0])
    need(re.fullmatch(r'[A-Za-z]:',drive) is not None)
    need(drive.lower()==ntpath.splitdrive(root)[0].lower())
    need(ntpath.normcase(ntpath.normpath(selected.get('WINDIR',root)))==ntpath.normcase(ntpath.normpath(root)))
    for name in ('TEMP','TMP','LOCALAPPDATA','APPDATA','USERPROFILE','PROGRAMDATA'):
        need(absolute(selected.get(name,'')))
    selected.update(SYSTEMDRIVE=drive,WINDIR=root)
    result = {name:selected[name.upper()] for name in ALLOWED if name.upper() in selected}
    # The pinned child is Windows PowerShell, not the parent's PowerShell 7.
    # Do not inherit user/third-party module search paths across that boundary.
    result['PSModulePath'] = ntpath.join(root,r'System32\WindowsPowerShell\v1.0\Modules')
    result['PYTHONIOENCODING'] = 'utf-8'
    return result


def powershell(environment):
    return Path(environment['SystemRoot'])/'System32/WindowsPowerShell/v1.0/powershell.exe'


def synthetic_directory(directory):
    path = Path(directory).resolve(strict=True)
    need(path.is_dir() and path.parent==Path(tempfile.gettempdir()).resolve()
         and path.name.startswith(PREFIX))
    return path


def probe(directory,*,source=None):
    """Actual two-hop Windows process check, no visible window or input.

    Each directory is one-shot. stdout is fixed probe metadata ONLY, not worker
    output. No original input/run/grant/claim is opened or created.
    """
    directory = synthetic_directory(directory)
    environment = safe_environment(source)
    executable = powershell(environment).resolve(strict=True)
    need(os.name=='nt' and executable.is_file())
    intent = {'kind':'NOURA_SYNTHETIC_ENVIRONMENT_PROBE_V01','nonce':uuid.uuid4().hex,
              'root':str(directory),'wrapper_sha256':hashlib.sha256(WRAPPER.read_bytes()).hexdigest(),
              'executable':str(executable),'SystemDrive':environment['SystemDrive'],
              'SystemRoot':environment['SystemRoot'],'ProgramData':environment['ProgramData'],
              'key_input':False,'DEV_calls':0}
    with (directory/'offline-probe-intent.json').open('x',encoding='utf-8') as output:
        json.dump(intent,output,ensure_ascii=False)
    code = None
    phase = 'SPAWN'
    try:
        result = subprocess.run([str(executable),'-NoLogo','-NoProfile','-NonInteractive',
            '-File',str(WRAPPER),'-ProbeRoot',str(directory)],cwd=directory,env=environment,
            stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.PIPE,
            creationflags=subprocess.CREATE_NO_WINDOW,timeout=40)
        code = result.returncode
        if code!=0:
            match = re.fullmatch(rb'SYNTHETIC_ENVIRONMENT_PROBE_REJECTED_NO_RETRY:(ROOT|INTENT|SOURCE|ENVIRONMENT|IDENTITY|SPAWN|WAIT|CHILD_RESULT)\s*',result.stderr)
            phase = match[1].decode('ascii') if match else 'UNCLASSIFIED_CHILD_FAILURE'
        need(code==0 and len(result.stdout)<=16384)
        phase = 'DECODE_AND_VALIDATE'
        value = strict_json(result.stdout.decode('utf-8-sig'))
        need(set(value)=={'kind','nonce','outer','child','owned_child_exit','DEV_calls','key_input'})
        need(value['kind']=='NOURA_SYNTHETIC_ENVIRONMENT_RESULT_V01' and value['nonce']==intent['nonce'])
        need(type(value['owned_child_exit']) is int and value['owned_child_exit']==0)
        need(value['DEV_calls']==0 and value['key_input'] is False)
        need(value['outer']['pid']!=value['child']['pid'])
        for facts in (value['outer'],value['child']):
            need(set(facts)=={'pid','start_ticks','executable','SystemDrive','SystemRoot','ProgramData','expanded_cache_path','intent_sha256','input_read'})
            need(type(facts['pid']) is int and facts['pid']>0)
            need(type(facts['start_ticks']) is str and re.fullmatch(r'\d{15,20}',facts['start_ticks']) is not None)
            need(ntpath.normcase(facts['executable'])==ntpath.normcase(str(executable)))
            need(facts['SystemDrive']==environment['SystemDrive'] and facts['SystemRoot']==environment['SystemRoot']
                 and facts['ProgramData']==environment['ProgramData'] and facts['input_read'] is False)
            need(facts['intent_sha256']==hashlib.sha256((directory/'offline-probe-intent.json').read_bytes()).hexdigest())
            need(ntpath.normcase(ntpath.normpath(facts['expanded_cache_path']))==ntpath.normcase(
                ntpath.normpath(environment['SystemDrive']+'/ProgramData/Microsoft/Windows/Caches')))
        need(not any('%SystemDrive%' in str(x) for x in directory.rglob('*')))
        with (directory/'offline-probe-result.json').open('x',encoding='utf-8') as output:
            json.dump(value,output,ensure_ascii=False,indent=2)
        return value
    except Exception:
        with (directory/'offline-probe-failure.json').open('x',encoding='utf-8') as output:
            json.dump({'status':'PRESERVE_SYNTHETIC_PROBE_NO_RETRY','exit_code':code,
                       'phase':phase,'DEV_calls':0,'key_input':False},output)
        raise Rejected() from None


if __name__=='__main__':
    print('{"status":"OFFLINE_ENVIRONMENT_PROBE_LIBRARY_ONLY","key_input":false,"DEV_calls":0}')
