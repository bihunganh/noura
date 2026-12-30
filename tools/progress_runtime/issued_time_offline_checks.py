"""All suites, modeling consumed adapter295 as a locked TEMP preparation only."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import subprocess
import tempfile
from unittest.mock import patch

import clock_adapter_controller as adapter
import clock_adapter_offline_checks as inherited
import issued_time_runner as issued


def explicit_git_environment(check_output, call, *args, **kwargs):
    # unittest patch.dict(os.environ) round-trips an empty Windows CRT variable
    # through putenv, which can delete its inherited OS representation. Preserve
    # the exact Python environment (including empty GIT_CONFIG_VALUE_n), rather
    # than dropping Git's injected configuration or weakening repository checks.
    if isinstance(call, (list, tuple)) and call and Path(call[0]).name.lower() in {'git', 'git.exe'}:
        kwargs.setdefault('env', dict(os.environ))
    return check_output(call, *args, **kwargs)


def _checks():
    issued.package()
    validate, original = adapter.package, adapter.CAPSULE
    expected = adapter.frozen.c.sha(original)
    actual, _ = validate(original)
    with tempfile.TemporaryDirectory(prefix='noura-issued-locked-adapter-') as tmp, ExitStack() as stack:
        fixture = Path(tmp)/'locked-adapter.json'
        fixture.write_text(json.dumps({**actual, 'live_permitted':False,
                                      'measurement_start_approved':False,
                                      'measurement_run_id':None, 'start_authorization_file':''}), encoding='utf-8')
        def package(capsule=None): return validate(fixture if capsule is None else capsule)
        stack.enter_context(patch.object(adapter, 'CAPSULE', fixture))
        stack.enter_context(patch.object(adapter, 'package', side_effect=package))
        code = inherited.main()
    validate(original)
    assert adapter.frozen.c.sha(original) == expected
    issued.package()
    print('ISSUED_OFFLINE_ONLY_ALL_CONSUMED_EVIDENCE_UNCHANGED')
    return code


def main():
    original = subprocess.check_output
    with patch.object(subprocess, 'check_output', side_effect=lambda call, *a, **kw: explicit_git_environment(original, call, *a, **kw)):
        return _checks()


if __name__ == '__main__': raise SystemExit(main())
