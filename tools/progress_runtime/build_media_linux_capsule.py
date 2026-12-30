"""Materialize only already downloaded public assets; never execute/install.

No network, credentials, environment probes, host provisioning or DEV calls.
Writes a NEW external directory; preserves all historical capsules and receipts.
"""
import hashlib
import json
from pathlib import Path, PurePosixPath
import posixpath
import tarfile
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[2]
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261210-m3-host-offline-build-v01')


def safe(name):
    p = PurePosixPath(name)
    assert not p.is_absolute() and '..' not in p.parts and '\\' not in name and ':' not in name
    return p


def main():
    lock = json.loads((BASE / 'linux-public-assets-lock.json').read_bytes())
    for row in lock.values():
        data = (BASE / row['name']).read_bytes()
        assert len(data) == row['size'] and hashlib.sha256(data).hexdigest() == row['sha256']
    out = BASE / ('linux-capsule-' + uuid.uuid4().hex)
    out.mkdir(exist_ok=False)
    files = {}
    components = {}

    def write(name, data, executable=False):
        safe(name)
        assert name not in files
        # Windows is case-insensitive. Never silently overwrite target-Linux
        # paths. Non-decoder terminal databases are explicitly omitted below.
        parts = PurePosixPath(name).parts
        for i in range(1, len(parts)+1):
            prefix = '/'.join(parts[:i])
            assert components.setdefault(prefix.casefold(), prefix) == prefix
        path = out.joinpath(*PurePosixPath(name).parts)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        files[name] = {'sha256': hashlib.sha256(data).hexdigest(), 'executable': executable}

    with tarfile.open(BASE / lock['python']['name'], 'r:gz') as archive:
        members = {m.name.rstrip('/'): m for m in archive.getmembers()}
        def contents(member, seen=None):
            seen = set() if seen is None else seen
            assert member.name not in seen
            seen.add(member.name)
            safe(member.name)
            if member.isfile():
                return archive.extractfile(member).read()
            assert member.issym() or member.islnk()
            target = posixpath.normpath(posixpath.join(posixpath.dirname(member.name), member.linkname) if member.issym() else member.linkname)
            safe(target)
            assert target.startswith('python/') and target in members
            return contents(members[target], seen)
        for member in members.values():
            safe(member.name)
            assert member.name.startswith('python/') or member.name == 'python'
            if not member.isdir() and not member.name.startswith('python/share/terminfo/'):
                write(member.name, contents(member), bool(member.mode & 0o111))
    with zipfile.ZipFile(BASE / lock['Pillow']['name']) as wheel:
        for entry in wheel.infolist():
            safe(entry.filename)
            assert not ((entry.external_attr >> 16) & 0o170000) == 0o120000
            if not entry.is_dir():
                write('python/lib/python3.14/site-packages/' + entry.filename, wheel.read(entry))
    write('worker/linux_normalize.py', (ROOT / 'supabase/media_host/linux_normalize.py').read_bytes())
    write('worker/media_normalize_v01.py', (ROOT / 'supabase/proposals/media_normalize_v01.py').read_bytes())
    manifest = {'kind': 'NOURA_LINUX_PHOTO_CAPSULE_V1', 'target': 'Ubuntu24.04_x86_64_glibc',
                'Python': '3.14.11', 'Pillow': '13.0.0', 'assets': lock,
                'files_sha256': {k: v['sha256'] for k, v in sorted(files.items())},
                'executable_paths': sorted(k for k, v in files.items() if v['executable']),
                'symlinks_materialized_as_regular_files': True,
                'excluded_unused_archive_prefixes': ['python/share/terminfo/'],
                'Linux_execution': 'PENDING_OWNER_HOLD', 'OS_library_isolation': 'PENDING_LINUX_PROOF'}
    raw = (json.dumps(manifest, sort_keys=True, separators=(',', ':')) + '\n').encode()
    (out / 'capsule.json').write_bytes(raw)
    bundle = out.with_suffix('.zip')
    with zipfile.ZipFile(bundle, 'x', compression=zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(p for p in out.rglob('*') if p.is_file()):
            name = path.relative_to(out).as_posix()
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (0o100755 if name in manifest['executable_paths'] else 0o100644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, path.read_bytes())
    result = {'status': 'MATERIALIZED_NOT_EXECUTED', 'directory': str(out), 'archive': str(bundle),
              'archive_sha256': hashlib.sha256(bundle.read_bytes()).hexdigest(),
              'capsule_sha256': hashlib.sha256(raw).hexdigest(), 'files': len(files), 'remote_calls': 0}
    result_text = json.dumps(result, indent=2) + '\n'
    (BASE / ('linux-capsule-build-result-' + out.name + '.json')).write_text(result_text, encoding='utf-8')
    (BASE / 'linux-capsule-build-result.json').write_text(result_text, encoding='utf-8')
    print(json.dumps(result))


if __name__ == '__main__':
    main()
