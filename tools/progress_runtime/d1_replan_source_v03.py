"""New explicit replan baseline, not a modification of historical source pins.
Loads only immutable pure parsing/oracle code; retired execution wrappers stay
retired and are never patched or invoked to reinterpret changed business docs.
"""
import importlib
from functools import lru_cache
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace

import sr2_activation_v2 as s

ROOT=Path(__file__).resolve().parents[2]
BASELINE=ROOT/'docs/m3/PROGRESS_M3_D1_V03_REPLAN_BASELINE_20261208.json'
APPROVED={'docs/ACCEPTANCE_CRITERIA.md','docs/PRODUCT_SPEC.md','docs/THESIS_SCOPE_V2.md'}


def check():
    b=s.read(BASELINE);s.need(b['kind']=='NOURA_D1V03_OWNER_REPLAN_BASELINE' and b['no_new_runtime_authority'] is True)
    s.need(set(b['approved_active_doc_changes'])==APPROVED)
    old=b['historical_sources_sha256'];current=b['current_sources_sha256']
    s.need(len(old)==701 and len(current)==706 and APPROVED.isdisjoint(old))
    s.need(set(current)-set(old)==APPROVED|{'docs/DELIVERY_PLAN_20261215.md','docs/handoff/NOURA_M3_REPLAN_NOTICE_20261208.txt'})
    for rel,h in current.items():
        path=(ROOT/rel).resolve();s.need(path.is_relative_to(ROOT.resolve()) and s.digest(path)==h)
        if rel in old:s.need(h==old[rel])
    before=b['original_runtime_historical_sha256'];after=b['original_runtime_current_sha256']
    for rel in APPROVED:
        item=b['approved_active_doc_changes'][rel]
        s.need(item['historical_sha256']==before[rel] and item['current_sha256']==current[rel])
        s.need(s.digest(item['historical_snapshot'])==before[rel])
    s.need(len(before)==len(after)==341 and set(before)==set(after))
    for rel,h in after.items():
        path=(s.frozen.ORIGIN/rel).resolve();s.need(path.is_relative_to(s.frozen.ORIGIN.resolve()) and s.digest(path)==h)
        s.need(h==(current[rel] if rel in APPROVED else before[rel]))
    for path,h in b['protected_external_sha256'].items():s.need(s.digest(path)==h)
    # Existing tool/evidence maps are immutable documents, not active-doc gates.
    p=s.read(ROOT/'docs/m3/PROGRESS_M3_D1_ACTIVATION_PACKAGE_20261208.json')
    for path,h in {**p['original_evidence_sha256'],**p['toolchain_sha256']}.items():s.need(s.digest(path)==h)
    sr=s.read(ROOT/'docs/m3/PROGRESS_M3_SR2_V2_RESULTS_20261208.json')
    for rel,h in p['SR2_run_files_sha256'].items():s.need(s.digest(Path(sr['evidence_root'])/rel)==h)
    for name in ('PROGRESS_M3_D1_V2_RESULT_20261208.receipt.json','PROGRESS_M3_D1_OWNER_DISCOVERY_RESULT_20261208.receipt.json'):
        receipt=s.read(ROOT/'docs/m3'/name)
        for rel,h in receipt['root_file_sha256'].items():s.need(s.digest(Path(receipt['run_root'])/rel)==h)
    for repo,branch in [(ROOT,b'feat/m3-completion-20261207'),(s.frozen.ORIGIN,b'feat/ai-workflow-v2')]:
        s.need(subprocess.check_output(['git','branch','--show-current'],cwd=repo).strip()==branch)
        s.need(subprocess.check_output(['git','rev-parse','HEAD'],cwd=repo).strip()==b'baa327057527ba9c3648e0a270e02e3f05b132f7')
        s.need(not subprocess.check_output(['git','diff','--cached','--name-only'],cwd=repo).strip())
    return b


@lru_cache(maxsize=1)
def reader():
    check()
    location=str(s.frozen.ORIGIN/'tools/progress_runtime')
    if location not in sys.path:sys.path.insert(0,location)
    module=importlib.import_module('sdk_read_runner')
    for dependency,name in ((module,'sdk_read_runner.py'),(module.c,'r0_runner.py'),(module.oracle,'w1_recovery_metadata.py'),(module.oracle.frozen,'w1_protocol.py')):
        s.need(Path(dependency.__file__).resolve()==(Path(location)/name).resolve())
    # Do not expose package(), permit(), live() or transport methods.
    return SimpleNamespace(unwrap=module.c.unwrap,metadata=module.metadata,stable=module.stable)
