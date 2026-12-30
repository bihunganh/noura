"""Static artifact proof only, not Linux decoder execution."""
import ast
import hashlib
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[2]
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-host-offline-build-v01')


def main():
    result = json.loads((BASE / 'linux-capsule-build-result.json').read_bytes())
    root = Path(result['directory'])
    raw = (root / 'capsule.json').read_bytes()
    manifest = json.loads(raw)
    sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    assert hashlib.sha256(raw).hexdigest() == result['capsule_sha256']
    assert sha(Path(result['archive'])) == result['archive_sha256']
    actual = {p.relative_to(root).as_posix(): sha(p) for p in root.rglob('*') if p.is_file() and p.name != 'capsule.json'}
    assert actual == manifest['files_sha256']
    assert (root / 'python/bin/python3.14').read_bytes()[:4] == b'\x7fELF'
    assert actual['worker/media_normalize_v01.py'] == sha(ROOT / 'supabase/proposals/media_normalize_v01.py')
    ast.parse((root / 'worker/linux_normalize.py').read_bytes())
    assert manifest['Linux_execution'] == 'PENDING_OWNER_HOLD'
    with zipfile.ZipFile(result['archive']) as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == len(actual) + 1
        assert (archive.getinfo('python/bin/python3.14').external_attr >> 16) & 0o111
    print(json.dumps({'status':'STATIC_ARTIFACT_PASS_NOT_LINUX_EXECUTED','checks':9,'files':len(actual),'remote_calls':0}))


if __name__ == '__main__':
    main()
