"""All frozen/preparation/recovery tests under locked fixtures and loopback fence."""
from contextlib import ExitStack
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import w1_retry1_runner as parent
import w1_recovery_runner as runner
import run_w1_offline_checks as inherited


def main():
    runner.validate_package()
    validate=parent.validate_package
    with tempfile.TemporaryDirectory(prefix="noura-recovery-locked-parent-") as temp,ExitStack() as stack:
        locked=parent.common.read(parent.WRAPPER)
        locked.update(live_permitted=False,auth_start_approved=False,start_authorization_file="")
        path=Path(temp)/"parent.json";path.write_text(json.dumps(locked),encoding="utf-8")
        def check_parent(wrapper=None,*,git=True):return validate(path if wrapper is None else wrapper,git=git)
        stack.enter_context(patch.object(parent,"WRAPPER",path))
        stack.enter_context(patch.object(parent,"validate_package",side_effect=check_parent))
        code=inherited.main()
    # Proposal oracle is pure; no network or runtime construction.
    contract=Path(__file__).resolve().parents[1]/"progress_contract"
    sys.path.insert(0,str(contract))
    suite=unittest.defaultTestLoader.loadTestsFromName("test_w1_recovery_manifest")
    result=unittest.TextTestRunner(verbosity=2).run(suite)
    runner.validate_package()
    return code or (0 if result.wasSuccessful() else 1)


if __name__=="__main__":raise SystemExit(main())
