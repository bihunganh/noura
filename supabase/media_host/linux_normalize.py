"""Linux capsule child; framed RAM input only, never credentials or filenames.

Reuses the frozen decoder/policy unchanged. Linux execution is not validated
on Windows; verify the new capsule before importing any Pillow code.
"""
import hashlib
import json
import pathlib
import platform
import struct
import sys
import types


def main():
    try:
        if sys.argv[1:] != ['--worker']:
            return 2
        root = pathlib.Path(__file__).resolve().parent.parent
        raw = (root / 'capsule.json').read_bytes()
        capsule = json.loads(raw)
        assert capsule['kind'] == 'NOURA_LINUX_PHOTO_CAPSULE_V1'
        assert sys.platform == 'linux' and platform.machine() == 'x86_64'
        assert platform.python_version() == '3.14.11' and sys.abiflags == ''
        digest = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
        actual = {p.relative_to(root).as_posix(): digest(p) for base in ['python', 'worker']
                  for p in (root / base).rglob('*') if p.is_file() and not p.is_symlink()}
        assert not any(p.is_symlink() for base in ['python', 'worker'] for p in (root / base).rglob('*'))
        assert actual == capsule['files_sha256']
        assert pathlib.Path(sys.executable).resolve() == root / 'python/bin/python3.14'
        sys.path.append(str(root / 'python/lib/python3.14/site-packages'))
        from PIL import __version__
        assert __version__ == '13.0.0'
        frozen = root / 'worker/media_normalize_v01.py'
        module = types.ModuleType('noura_frozen_normalizer')
        module.__file__ = str(frozen)
        sys.modules[module.__name__] = module
        exec(compile(frozen.read_bytes(), str(frozen), 'exec'), module.__dict__)
        # Replace only the Windows inventory verifier after exact Linux checks.
        # The frozen decoder, policy, metadata stripping and process limits run.
        build = hashlib.sha256(raw).hexdigest()
        module.codec_check = lambda: build
        policy = module.PhotoPolicy()
        module._process_limit(policy)
        import resource
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        header = sys.stdin.buffer.read(4)
        assert len(header) == 4
        size = struct.unpack('!I', header)[0]
        assert 0 < size <= policy.input_bytes
        data = sys.stdin.buffer.read(size)
        assert len(data) == size and not sys.stdin.buffer.read(1)
        descriptor, encoded = module.normalize_bytes(data, policy)
        metadata = module.canonical(descriptor).encode()
        sys.stdout.buffer.write(struct.pack('!I', len(metadata)) + metadata + struct.pack('!I', len(encoded)) + encoded)
        sys.stdout.buffer.flush()
        return 0
    except Exception:
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
