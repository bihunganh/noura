"""Prepared D1v07 RETRY1 private-console launcher. No grant minting or automatic retry.

Default prints a plan. All effectful modes require a fresh external owner grant.
Provider keys are never arguments, environment, files, IPC or captured output.
"""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import time

import d1_private_input_v04_retry1 as bridge

d=bridge.d
WRAPPER=d.ROOT/'tools/progress_runtime/d1_console_host_v07_retry1.ps1'
FALSE={'DEV_calls':0,'provider_verified':False,'runtime_gate':False,'automatic_retry':False}


def safe_environment():
    from d1_launcher_environment_offline_v01 import safe_environment as reviewed
    return reviewed()


def process_start_ticks(pid):
    """Exact instance identity, FILETIME -> .NET ticks; no timestamp string roundtrip."""
    import ctypes as ct
    from ctypes import wintypes as wt
    d.need(os.name=='nt' and type(pid) is int and pid>0)
    kernel=ct.WinDLL('kernel32',use_last_error=True)
    kernel.OpenProcess.argtypes=[wt.DWORD,wt.BOOL,wt.DWORD];kernel.OpenProcess.restype=wt.HANDLE
    kernel.GetProcessTimes.argtypes=[wt.HANDLE,*([ct.POINTER(wt.FILETIME)]*4)]
    kernel.GetProcessTimes.restype=wt.BOOL;kernel.CloseHandle.argtypes=[wt.HANDLE]
    handle=kernel.OpenProcess(0x1000,False,pid);d.need(bool(handle))
    try:
        creation,exit_time,kernel_time,user_time=(wt.FILETIME() for _ in range(4))
        d.need(bool(kernel.GetProcessTimes(handle,ct.byref(creation),ct.byref(exit_time),ct.byref(kernel_time),ct.byref(user_time))))
        return str((creation.dwHighDateTime<<32)+creation.dwLowDateTime+504911232000000000)
    finally:kernel.CloseHandle(handle)


def intent_body(context):
    return {'kind':'D1V07R1_CONSOLE_LAUNCH_INTENT','input_claim_sha256':context.claim_sha,
            'package_sha256':d.digest(d.PACKAGE),'manifest_sha256':d.digest(d.MANIFEST),
            'wrapper_sha256':d.digest(WRAPPER),'issued_at':d.now().isoformat(),
            'nonce':d.s.secrets.token_hex(16)}


def validate_intent(context):
    packet=d.read(context.root/'console-launch-intent.json')
    body=bridge.verify(packet,context.controller_seal)
    d.need(set(body)=={'kind','input_claim_sha256','package_sha256','manifest_sha256',
                      'wrapper_sha256','issued_at','nonce'})
    d.need(body['kind']=='D1V07R1_CONSOLE_LAUNCH_INTENT' and body['input_claim_sha256']==context.claim_sha)
    d.need(body['package_sha256']==d.digest(d.PACKAGE) and body['manifest_sha256']==d.digest(d.MANIFEST))
    d.need(body['wrapper_sha256']==d.digest(WRAPPER) and bridge.model.nonce32(body['nonce']))
    d.need(d.stamp(context.claim['issued_at'])<=d.stamp(body['issued_at'])<d.stamp(context.claim['expires_at']))
    return body


def claim_spawn(p):
    d.check_package();context=bridge.Context(p);validate_intent(context)
    d.need(not (context.root/'console-launched.json').exists())
    d.need(not d.root_for(p).exists() and not d.permit_path(p).exists())
    d.write(context.root/'console-spawn-intent.json',bridge.signed({
        'kind':'D1V07R1_CONSOLE_SPAWN_CLAIM','input_claim_sha256':context.claim_sha,
        'launch_intent_sha256':d.digest(context.root/'console-launch-intent.json')},context.controller_seal))
    return {'status':'SPAWN_CLAIMED',**FALSE}


def require_console_parent(context,parent_pid,*,expired=False):
    # Receipt publication may race the new console. No key read occurs here.
    deadline=time.monotonic()+10
    receipt=context.root/'console-launched.json'
    while not receipt.exists() and time.monotonic()<deadline:
        context.recheck(expired=expired)
        time.sleep(0.05)
    validate_intent(context)
    spawn=bridge.verify(d.read(context.root/'console-spawn-intent.json'),context.controller_seal)
    d.need(spawn=={'kind':'D1V07R1_CONSOLE_SPAWN_CLAIM','input_claim_sha256':context.claim_sha,
                  'launch_intent_sha256':d.digest(context.root/'console-launch-intent.json')})
    value=bridge.verify(d.read(receipt),context.controller_seal)
    d.need(set(value)=={'kind','input_claim_sha256','launch_intent_sha256','spawn_intent_sha256',
                       'console_pid','started_at','start_ticks','executable','wrapper_sha256','raw_output_captured','automatic_retry'})
    d.need(value['kind']=='D1V07R1_CONSOLE_LAUNCHED' and type(parent_pid) is int and parent_pid>0)
    d.need(value['console_pid']==parent_pid and type(value['console_pid']) is int)
    d.need(value['input_claim_sha256']==context.claim_sha and value['wrapper_sha256']==d.digest(WRAPPER))
    d.need(value['launch_intent_sha256']==d.digest(context.root/'console-launch-intent.json'))
    d.need(value['spawn_intent_sha256']==d.digest(context.root/'console-spawn-intent.json'))
    d.need(value['raw_output_captured'] is False and value['automatic_retry'] is False)
    d.need(Path(value['executable']).resolve()==Path(context.p['console_host_executable']).resolve())
    d.need(type(value['start_ticks']) is str and value['start_ticks']==process_start_ticks(parent_pid))
    d.need(d.stamp(context.claim['issued_at'])<=d.stamp(value['started_at'])<d.stamp(context.claim['expires_at']))
    return value


def open_console(p):
    d.check_package();context=bridge.Context(p)
    d.need(not d.root_for(p).exists() and not d.permit_path(p).exists())
    d.write(context.root/'console-launch-intent.json',bridge.signed(intent_body(context),context.controller_seal))
    try:
        # Only this metadata helper is captured. The private child owns a new console.
        result=subprocess.run([p['console_host_executable'],'-NoLogo','-NoProfile','-NonInteractive',
                               '-File',str(WRAPPER),'-LaunchConsole'],cwd=d.ROOT,env=safe_environment(),
                              stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=120)
        d.need(result.returncode==0 and len(result.stdout)<=16384)
        value=d.s.decode(result.stdout)
        d.need(type(value) is dict and set(value)=={'console_pid','started_at','start_ticks','executable'})
        d.need(type(value['console_pid']) is int and value['console_pid']>0)
        d.need(Path(value['executable']).resolve()==Path(p['console_host_executable']).resolve())
        d.stamp(value['started_at'])
        d.need(type(value['start_ticks']) is str and value['start_ticks']==process_start_ticks(value['console_pid']))
        d.need((context.root/'console-spawn-intent.json').exists())
        body={'kind':'D1V07R1_CONSOLE_LAUNCHED','input_claim_sha256':context.claim_sha,
              'launch_intent_sha256':d.digest(context.root/'console-launch-intent.json'),
              'spawn_intent_sha256':d.digest(context.root/'console-spawn-intent.json'),
              **value,'wrapper_sha256':d.digest(WRAPPER),'raw_output_captured':False,'automatic_retry':False}
        d.write(context.root/'console-launched.json',bridge.signed(body,context.controller_seal))
        return {'status':'CONSOLE_OPENED_INPUT_ONLY','console_pid':value['console_pid'],**FALSE}
    except Exception:
        d.write(context.root/'console-launch-failure.json',bridge.signed({
            'kind':'D1V07R1_CONSOLE_LAUNCH_FAILED','code':'PRESERVE_INPUT_NO_RETRY',**FALSE},context.controller_seal))
        raise bridge.header.SafeError() from None


def record_exit(p,code):
    d.need(type(code) is int and 0<=code<=255)
    context=bridge.Context(p,expired=True)
    require_console_parent(context,os.getppid(),expired=True)
    d.write(context.root/'console-worker-exit.json',bridge.signed({
        'kind':'D1V07R1_CONSOLE_WORKER_EXIT','worker_exit_code':code,'console_pid':os.getppid(),
        'input_claim_sha256':context.claim_sha,'observed_at':d.now().isoformat(),**FALSE},context.controller_seal))
    return {'status':'RETURN_FOR_POSTFLIGHT','worker_exit_code':code,**FALSE}


def main(argv=None):
    class Quiet(argparse.ArgumentParser):
        def error(self,_):self.exit(2,'D1V07R1_LAUNCH_ARGUMENTS_REJECTED\n')
    parser=Quiet();mode=parser.add_mutually_exclusive_group()
    for flag in ('check','prepare-input','open-console','claim-spawn','record-exit'):
        mode.add_argument('--'+flag,action='store_true')
    parser.add_argument('--exit-code',type=int)
    a=parser.parse_args(argv)
    try:
        if not any((a.check,a.prepare_input,a.open_console,a.claim_spawn,a.record_exit)):
            value={'status':'PREPARED_NOT_APPROVED_NO_KEY_INPUT',**FALSE}
        else:
            p=d.check_package()
            if a.check:value={'status':'SOURCE_CHECK_ONLY',**FALSE}
            elif a.prepare_input:value=bridge.prepare(p)
            elif a.open_console:value=open_console(p)
            elif a.claim_spawn:value=claim_spawn(p)
            else:value=record_exit(p,a.exit_code)
        print(d.canonical(value).decode());return 0
    except Exception:
        print('D1V07R1_LAUNCH_REJECTED_PRESERVE_NO_RETRY',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
