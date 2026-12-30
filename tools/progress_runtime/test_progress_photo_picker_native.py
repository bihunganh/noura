"""Existing JDK17-compatible compile/JVM checks only; no Android/device/network."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[2]
BASE = Path('C:/Users/naru miner/AppData/Local/NouraAI/validation/20261209-m3-native-photo-entry-offline')
JDK = Path('C:/Program Files/Android/Android Studio/jbr/bin')


def main():
    run = BASE / ('native-policy-' + uuid.uuid4().hex)
    run.mkdir()
    files = [ROOT / 'android/app/src/main/java/com/example/noura/ProgressPhotoPickPolicy.java', ROOT / 'tools/progress_runtime/ProgressPhotoPickPolicyTest.java']
    hashes = {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    env = {k: v for k, v in os.environ.items() if k.upper() in {'PATH', 'SYSTEMROOT', 'SYSTEMDRIVE', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'}}
    def call(exe, args, log):
        result = subprocess.run([str(JDK / (exe + '.exe')), *args], capture_output=True, env=env, creationflags=subprocess.CREATE_NO_WINDOW, timeout=30)
        (run / log).write_bytes(result.stdout + result.stderr)
        assert result.returncode == 0, str(run / log)
        return result.stdout.decode('utf-8')
    call('javac', ['--release', '17', '-d', str(run / 'classes'), *map(str, files)], 'compile.log')
    result = json.loads(call('java', ['-cp', str(run / 'classes'), 'com.example.noura.testing.ProgressPhotoPickPolicyTest'], 'test.log'))
    assert result['status'] == 'PASS'
    assert all(hashlib.sha256(Path(p).read_bytes()).hexdigest() == h for p, h in hashes.items())
    (run / 'result.json').write_text(json.dumps({**result, 'inputs_sha256': hashes}, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({**result, 'evidence': str(run)}))


if __name__ == '__main__':
    main()
