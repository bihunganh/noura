"""Run all offline suites with consumed preparation capsules locked in TEMP only.

Original capsule bytes/live flags and run artifacts are never changed. The
inherited suite also fences DNS/connect to literal loopback before discovering
all tests. This adapter accounts for RECOVERY already having been consumed.
"""
from contextlib import ExitStack
from pathlib import Path
import json
import tempfile
from unittest.mock import patch

import w1_recovery_runner as recovery
import run_w1_recovery_offline_checks as inherited

def main():
    validate=recovery.validate_package
    _,actual=validate()
    original_sha=recovery.common.sha(recovery.WRAPPER)
    original_path=recovery.WRAPPER
    with tempfile.TemporaryDirectory(prefix='noura-sdk-locked-recovery-') as temp,ExitStack() as stack:
        locked={**actual,'live_permitted':False,'auth_start_approved':False,'start_authorization_file':''}
        path=Path(temp)/'recovery-locked.json';path.write_text(json.dumps(locked),encoding='utf-8')
        def fixture(wrapper=None,*,git=True):return validate(path if wrapper is None else wrapper,git=git)
        stack.enter_context(patch.object(recovery,'WRAPPER',path))
        stack.enter_context(patch.object(recovery,'validate_package',side_effect=fixture))
        code=inherited.main()
    validate()
    assert recovery.common.sha(original_path)==original_sha
    return code

if __name__=='__main__':raise SystemExit(main())
