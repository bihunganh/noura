"""B2 preparation checks; frozen B1 suite supplies all TEMP locks/socket fences."""
import issued_time_runner as b1
import issued_time_offline_checks as inherited
import issued_time_b2_retry1_runner as b2
from unittest.mock import patch
import subprocess


def checks():
    b2.package()
    before=b1.sha(b1.CAPSULE)
    code=inherited.main()
    b2.package()
    assert b1.sha(b1.CAPSULE)==before
    print('B2_PREPARATION_ONLY_NO_AUTH_DEV_ALL_OLD_EVIDENCE_UNCHANGED')
    return code


def main():
    original=subprocess.check_output
    with patch.object(subprocess,'check_output',side_effect=lambda call,*a,**kw: inherited.explicit_git_environment(original,call,*a,**kw)):
        return checks()


if __name__=='__main__':raise SystemExit(main())
