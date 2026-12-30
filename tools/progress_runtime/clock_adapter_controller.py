"""Separate scope-adapter entry. Reuses immutable controller/helper; start locked."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import re
import sys
import uuid

import clock_probe_controller as frozen

REPO=frozen.REPO
CAPSULE=REPO/'docs/m3/PROGRESS_M3_CLOCK_ADAPTER_BUILD_20261207.json'
OLD=REPO/'docs/m3/PROGRESS_M3_CLOCK_BUILD_CAPSULE_20261207.json'
APPROVAL=REPO/'docs/m3/PROGRESS_M3_CLOCK_ADAPTER_APPROVAL_20261207.json'


def package(capsule=CAPSULE):
    frozen.package(OLD)
    w,approval=frozen.read(capsule),frozen.read(APPROVAL)
    frozen.need(w['purpose']=='M3_CLOCK_SCOPE_ADAPTER_FIX','ADAPTER_CAPSULE')
    frozen.need(w['consumed_capsule_sha256']==frozen.c.sha(OLD)==approval['consumed_clock_capsule_sha256'],'ADAPTER_PARENT_PIN')
    frozen.need(w['plan_sha256']==frozen.c.sha(frozen.PLAN),'ADAPTER_PLAN_PIN')
    frozen.need(approval['offline_fix_review_approved'] is True and approval['measurement_start_approved'] is False,'ADAPTER_BUILD_APPROVAL')
    frozen.need(w['Auth_allowed'] is False and w['Flutter_write_gate'] is False,'ADAPTER_GATES')
    required={APPROVAL.relative_to(REPO).as_posix(),OLD.relative_to(REPO).as_posix(),
      'tools/progress_runtime/clock_scope_adapter.mjs','tools/progress_runtime/clock_scope_adapter_test.cjs',
      'tools/progress_runtime/clock_adapter_controller.py','tools/progress_runtime/test_clock_adapter_controller.py'}
    frozen.need(required<=set(w['source_sha256']),'ADAPTER_SOURCE_SET')
    for rel,digest in w['source_sha256'].items():
        path=(REPO/rel).resolve()
        frozen.need(path.is_relative_to(REPO) and frozen.c.sha(path)==digest,'ADAPTER_SOURCE_PIN')
    root=frozen.live_root(w['consumed_clock_run_id'])
    frozen.need(all(frozen.c.sha(root/p)==digest for p,digest in w['consumed_clock_files_sha256'].items()),'ADAPTER_CONSUMED_RUN_PIN')
    return w,frozen.read(frozen.PLAN)


def permit(w):
    frozen.need(w.get('live_permitted') is True and w.get('measurement_start_approved') is True,
                'CLOCK_ADAPTER_MEASUREMENT_NOT_APPROVED')
    run=w.get('measurement_run_id')
    frozen.need(type(run) is str and str(uuid.UUID(run))==run and run!=w['consumed_clock_run_id'],'ADAPTER_RUN_ID')
    rel=w.get('start_authorization_file','')
    frozen.need(re.fullmatch(r'docs/m3/PROGRESS_M3_CLOCK_ADAPTER_START_\d{8}\.json',rel) is not None
                and rel in w['source_sha256'],'ADAPTER_START_PIN')
    a=frozen.read(REPO/rel)
    frozen.need(a['measurement_start_approved'] is True and a['measurement_run_id']==run
                and a['plan_sha256']==w['plan_sha256'] and bool(a['owner_statement'].strip()),'ADAPTER_START_BINDING')


def root(run):
    frozen.need(str(uuid.UUID(run))==run,'ADAPTER_RUN_ID')
    base=(Path(os.environ['LOCALAPPDATA'])/'NouraAI/validation/m3-clock-adapter-live').resolve()
    result=(base/run).resolve()
    frozen.need(result.is_relative_to(base) and not result.is_relative_to(REPO),'ADAPTER_ROOT')
    return result


def serve(w,plan):
    permit(w)  # Before a new claim/helper/action; old permit/root are never reused.
    directory=root(w['measurement_run_id']);directory.mkdir(parents=True,exist_ok=False)
    frozen.write(directory/'claim.json',{'run_id':w['measurement_run_id'],
                 'capsule_sha256':frozen.c.sha(CAPSULE),'plan_sha256':frozen.c.sha(frozen.PLAN)})
    controller=frozen.Controller(directory,plan,kind=frozen.LIVE,run=w['measurement_run_id'])
    print(frozen.canonical({'notice':'READY'}),flush=True)
    try:
        while True:
            line=sys.stdin.buffer.readline(262145)
            frozen.need(line and len(line)<=262144 and line.endswith(b'\n'),'CLOCK_INPUT_LIMIT')
            request=json.loads(line);op=request.get('op')
            if op=='next':frozen.exact(request,{'op'});answer=controller.next()
            elif op=='dispatch':frozen.exact(request,{'op','call_id'});answer=controller.dispatch(request['call_id'])
            elif op=='reply':frozen.exact(request,{'op','call_id','payload'});answer=controller.reply(request['call_id'],request['payload'])
            elif op=='ambiguous':frozen.exact(request,{'op','call_id'});answer=controller.ambiguous(request['call_id'])
            elif op=='finish':
                frozen.exact(request,{'op'});frozen.need(controller.step>=7 or controller.unresolved,'CLOCK_NOT_FINISHED')
                answer=controller.result();frozen.write(directory/'result.json',answer)
                print(frozen.canonical(answer),flush=True);return 0
            else:raise frozen.ClockError('CLOCK_COMMAND')
            print(frozen.canonical(answer),flush=True)
    except Exception:
        if controller.pending and controller.pending['dispatched']:
            controller.ambiguous(controller.pending['action']['call_id'])
        else:controller._stop('CLOCK_INPUT_OR_IO_FAILED')
        if not (directory/'result.json').exists():frozen.write(directory/'result.json',controller.result())
        raise frozen.ClockError('CLOCK_ADAPTER_SERVE_STOPPED') from None
    finally:
        if controller.helper:controller.helper.abort()


def main(argv=None):
    class QuietParser(argparse.ArgumentParser):
        def error(self,_message):self.exit(2,'ADAPTER_ARGUMENTS_INVALID_REDACTED\n')
    p=QuietParser(description=__doc__);m=p.add_mutually_exclusive_group()
    m.add_argument('--check',action='store_true');m.add_argument('--serve',action='store_true')
    args=p.parse_args(argv)
    try:
        w,plan=package()
        if args.serve:return serve(w,plan)
        print('CLOCK_SCOPE_ADAPTER_OFFLINE_CHECK_PASS');return 0
    except Exception as error:
        print(str(error) if type(error) is frozen.ClockError else 'CLOCK_ADAPTER_STOP_REDACTED',file=sys.stderr);return 2


if __name__=='__main__':raise SystemExit(main())
