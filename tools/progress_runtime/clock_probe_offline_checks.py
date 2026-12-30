"""All offline suites, with consumed diagnostic preparation models in TEMP only."""
from contextlib import ExitStack
from pathlib import Path
import json
import tempfile
from unittest.mock import patch

import sdk_read_diagnostic_runner as diagnostic
import sdk_read_offline_checks as inherited
import clock_probe_controller as clock


def main():
    clock.package()
    validate=diagnostic.package
    original=diagnostic.WRAPPER
    expected=diagnostic.c.sha(original)
    actual=diagnostic.c.read(original)
    with tempfile.TemporaryDirectory(prefix='noura-clock-locked-preparation-') as temp, ExitStack() as stack:
        fixture=Path(temp)/'locked-diagnostic.json'
        fixture.write_text(json.dumps({**actual,'live_permitted':False,'auth_start_approved':False,
                                       'start_authorization_file':''}),encoding='utf-8')
        def package(wrapper=None):return validate(fixture if wrapper is None else wrapper)
        stack.enter_context(patch.object(diagnostic,'WRAPPER',fixture))
        stack.enter_context(patch.object(diagnostic,'package',side_effect=package))
        # Historical preparation tests require an absent root. Only their root function
        # is modeled; real consumed artifacts are checked by clock.package before/after.
        stack.enter_context(patch.object(diagnostic,'root',side_effect=lambda run:Path(temp)/'model-root'/run))
        code=inherited.main()
    validate(original)
    assert diagnostic.c.sha(original)==expected
    clock.package()
    print('CLOCK_OFFLINE_ONLY_CONSUMED_CAPSULES_UNCHANGED')
    return code


if __name__=='__main__':raise SystemExit(main())
