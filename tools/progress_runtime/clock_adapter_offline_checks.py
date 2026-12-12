"""Lock only TEMP preparation models; actual consumed clock283 stays immutable."""
from contextlib import ExitStack
from pathlib import Path
import json
import tempfile
from unittest.mock import patch

import clock_probe_controller as clock
import clock_probe_offline_checks as inherited
import clock_adapter_controller as adapter


def main():
    adapter.package()
    validate=clock.package;original=clock.CAPSULE;expected=clock.c.sha(original)
    actual=clock.read(original)
    with tempfile.TemporaryDirectory(prefix='noura-clock-adapter-locked-') as tmp,ExitStack() as stack:
        fixture=Path(tmp)/'locked-clock.json'
        fixture.write_text(json.dumps({**actual,'live_permitted':False,'measurement_start_approved':False,
           'measurement_run_id':None,'start_authorization_file':''}),encoding='utf-8')
        def package(capsule=None):return validate(fixture if capsule is None else capsule)
        stack.enter_context(patch.object(clock,'CAPSULE',fixture))
        stack.enter_context(patch.object(clock,'package',side_effect=package))
        code=inherited.main()
    validate(original);assert clock.c.sha(original)==expected
    adapter.package()
    print('ADAPTER_OFFLINE_ONLY_ALL_CONSUMED_EVIDENCE_UNCHANGED')
    return code


if __name__=='__main__':raise SystemExit(main())
