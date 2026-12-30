"""Rebuild the isolated M6 Android DEV package, using only public client settings.
Run from the M6 checkout after flutter pub get --offline. Never installs an APK.
"""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PIN = '7fec43363f94940e111b83a3df811ccb3f43f73aef4043cb7083f11779084081'
FLAGS = (
    'NOURA_M6_GROQ_VOICE',
    'NOURA_REVIEW_FULL_READ_V1', 'NOURA_M5_FOOD_RECOVERY',
    'NOURA_M5_FOOD_PILOT', 'NOURA_M5_MODULE_TEXT', 'NOURA_M5_WEIGHT_ACT',
    'NOURA_M5_WORKOUT_ACT', 'NOURA_M5_REVIEW_CALENDAR', 'NOURA_M5_EDGE_TOPIC',
    'NOURA_M5_WAIT_FOR_ISSUE', 'NOURA_M5_RECORDS',
    'NOURA_M6_MANUAL_LOG', 'NOURA_M6_PRIVATE_PHOTOS', 'NOURA_WORKOUT_DIAGNOSTICS',
)


def sha(file):
    with file.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def read_client_config(apk, config):
    if sha(apk) != PIN:
        raise SystemExit('Expected the preserved 7017 APK.')
    with zipfile.ZipFile(apk) as z:
        kernel = z.read('assets/flutter_assets/kernel_blob.bin')
    data = json.loads(config.read_text(encoding='utf-8-sig'))
    result = {k: data[k] for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')}
    if not all(isinstance(v, str) and v and v.encode() in kernel for v in result.values()):
        raise SystemExit('Client settings do not match 7017.')
    if not result['SUPABASE_PUBLISHABLE_KEY'].startswith('sb_publishable_'):
        raise SystemExit('Expected a public frontend key.')
    # In this exact pinned debug APK the pilot digest is in the string table
    # between two known entries. No account, session or privileged key is read.
    matches = re.findall(rb'ProviderScope([a-f0-9]{64})file:', kernel)
    if len(matches) != 1:
        raise SystemExit('Unable to validate pilot UI binding.')
    result['NOURA_M5_FOOD_OWNER_SHA256'] = matches[0].decode('ascii')
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--baseline-apk', type=Path, required=True)
    parser.add_argument('--public-config', type=Path, required=True)
    parser.add_argument('--gradle', type=Path, required=True)
    parser.add_argument('--personal-workout', action='store_true',
                        help='Only after approved H07 DEV deployment and access checks.')
    parser.add_argument('--profile', action='store_true',
                        help='Build the isolated ARM64 DEV profile for a physical device.')
    parser.add_argument('--resolve', action='store_true',
                        help='Allow Gradle to resolve missing artifacts of pinned dependencies.')
    args = parser.parse_args()
    mode = 'profile' if args.profile else 'debug'
    if args.profile and not args.personal_workout:
        parser.error('M6 profile requires the complete personal workout configuration.')
    cfg = read_client_config(args.baseline_apk, args.public_config)
    cfg.update(dict.fromkeys(FLAGS, 'true'))
    if args.personal_workout:
        cfg['NOURA_M6_PERSONAL_WORKOUT'] = 'true'
    if args.profile:
        cfg['NOURA_M6_PROFILE_DEV'] = 'true'
        cfg.pop('NOURA_WORKOUT_DIAGNOSTICS')
        if cfg['SUPABASE_URL'] != 'https://wuhxwgbhioooibquvbrt.supabase.co':
            raise SystemExit('Unexpected backend.')
    env = os.environ.copy()
    env['ORG_GRADLE_PROJECT_dart-defines'] = ','.join(
        base64.b64encode(f'{k}={v}'.encode()).decode() for k, v in cfg.items())
    env['FLUTTER_SUPPRESS_ANALYTICS'] = 'true'
    cmd = [str(args.gradle.resolve()), *([] if args.resolve else ['--offline']), '--no-daemon', '--console=plain',
           '--max-workers=2', '-Dorg.gradle.jvmargs=-Xmx2400m -XX:MaxMetaspaceSize=1024m',
           '-Pkotlin.compiler.execution.strategy=in-process',
           '-Ptarget=lib/main_m5_dev.dart', '-PassistantDevelopment=true',
           # The Flutter plugin otherwise adds all default ABIs, including
           # partial native-only slices without a matching Flutter engine.
           *(['-Pdisable-abi-filtering=true'] if args.profile else []),
           '-Ptarget-platform=' + (
               'android-arm64' if args.profile else 'android-arm,android-arm64,android-x64'),
           '-Ptrack-widget-creation=' + ('false' if args.profile else 'true'),
           ':app:assemble' + mode.title()]
    build = subprocess.run(cmd, cwd=ROOT / 'android', env=env,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    log = build.stdout
    for value in [*cfg.values(), env['ORG_GRADLE_PROJECT_dart-defines']]:
        if len(value) > 8:
            log = log.replace(value.encode(), b'[redacted]')
    log = re.sub(rb'[A-Za-z0-9+/=]{70,}', b'[redacted]', log)
    (ROOT / f'build/m6-8086-{mode}-gradle.log').write_bytes(log)
    if build.returncode:
        raise SystemExit(f'Gradle failed ({build.returncode}). See build/m6-8086-{mode}-gradle.log')
    apk = ROOT / f'build/app/outputs/apk/{mode}/app-{mode}.apk'
    with zipfile.ZipFile(apk) as z:
        if args.profile:
            if ('assets/flutter_assets/kernel_blob.bin' in z.namelist() or
                    'lib/arm64-v8a/libflutter.so' not in z.namelist()):
                raise SystemExit('Expected ARM64 AOT profile.')
            if {n.split('/')[1] for n in z.namelist() if n.startswith('lib/') and n.endswith('.so')} != {'arm64-v8a'}:
                raise SystemExit('Unexpected ABI in ARM64 profile.')
            kernel = z.read('lib/arm64-v8a/libapp.so')
        else:
            kernel = z.read('assets/flutter_assets/kernel_blob.bin')
        if z.testzip() or not all(v.encode() in kernel for v in list(cfg.values())[:3]):
            raise SystemExit('APK archive or frontend settings mismatch.')
        assets = [n for n in z.namelist() if n.startswith('assets/vn04/')
                  or n.endswith(('/libjnidispatch.so', '/libvosk.so'))]
        if assets or any(b'org/vosk/' in z.read(n) for n in z.namelist() if n.endswith('.dex')):
            raise SystemExit('Offline speech code or model in online-only M6.')
    label = 'PROFILE-DEV' if args.profile else 'DEV'
    output = ROOT / f'build/m6-8086/NOURA-M6-8086-{label}.apk'
    output.parent.mkdir(exist_ok=True)
    if output.exists() and sha(output) != sha(apk):
        raise SystemExit('Archive already exists. Preserve it before rebuilding.')
    shutil.copy2(apk, output)
    print('M6 APK verified', output.name, sha(output))


if __name__ == '__main__':
    main()

