"""Read-only packaging inspection. No build, credentials, adb, device or network.

The historical diagnostic inspector forbids INTERNET and expects another APK.
This leaf checks the real-app candidate without modifying that frozen contract.
It proves packaging only, never compiled Dart gate values or Android acceptance.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile

TOOLS = Path('C:/Android/Sdk/build-tools/36.0.0')
JAVA = Path('C:/Program Files/Android/Android Studio/jbr/bin/java.exe')
PACKAGE = 'com.example.noura.progressm3candidate'
VERSION = 5002


class CandidateCheckFailure(ValueError):
    """Static safe reason only, never APK contents, paths or tool stderr."""


def need(value, code):
    if not value:
        raise CandidateCheckFailure(code)


def digest(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def parse(badging, manifest, signature, rules):
    package = re.search(r"^package: name='([^']+)' versionCode='(\d+)'", badging, re.M)
    need(package and package.groups() == (PACKAGE, str(VERSION)), 'PACKAGE_VERSION')
    need("launchable-activity: name='com.example.noura.MainActivity'" in badging, 'LAUNCHER')
    need('ProgressDiagActivity' not in manifest, 'DIAGNOSTIC_LAUNCHER')
    sdks = re.findall(r"^(?:sdkVersion|minSdkVersion):'(\d+)'\s*$", badging, re.M)
    need(len(sdks) == 1 and int(sdks[0]) >= 28, 'MIN_SDK')
    # Build-tools36 emits expanded namespace and literal booleans. Accept only
    # this known Android namespace, preserving all existing safety checks.
    manifest = manifest.replace('http://schemas.android.com/apk/res/android:', 'android:')
    permissions = re.findall(r"^uses-permission(?:-sdk-\d+)?: name='([^']+)'", badging, re.M)
    need('android.permission.INTERNET' in permissions, 'INTERNET')
    allowed = {'android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE',
        PACKAGE + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'}
    need(set(permissions) <= allowed, 'UNEXPECTED_PERMISSION')
    for name, truth in [('allowBackup', False), ('fullBackupContent', False),
                        ('usesCleartextTraffic', False), ('debuggable', True)]:
        expected = r'(?:0xffffffff\b|=true\b)' if truth else r'(?:0x0\b|=false\b)'
        need(re.search(r'android:' + name + r'[^\n]*' + expected, manifest) is not None, name.upper())
    need('dataExtractionRules' in manifest, 'TRANSFER_RULES_REFERENCE')
    check_rules(rules)
    need(re.search(r'^Verifies\s*$', signature, re.M) is not None, 'SIGNATURE')
    certs = re.findall(r'^Signer #\d+ certificate SHA-256 digest: ([0-9a-fA-F]{64})\s*$', signature, re.M)
    need(len(certs) == 1, 'SIGNER_CERTIFICATE')
    return {'package': PACKAGE, 'version_code': VERSION, 'min_sdk': int(sdks[0]),
        'launcher': 'com.example.noura.MainActivity', 'permissions': permissions,
        'allow_backup': False, 'cleartext': False, 'debuggable': True,
        'certificate_sha256': certs[0].lower(), 'signature_verified': True,
        'scope': 'PACKAGING_ONLY_NOT_DART_GATES_OR_AUTH_STORAGE_ANDROID_ACCEPTANCE'}


def check_rules(rules):
    need('E: include' not in rules, 'TRANSFER_INCLUDES')
    sections = re.findall(r'E: (cloud-backup|device-transfer)\b([\s\S]*?)(?=E: (?:cloud-backup|device-transfer)\b|\Z)', rules)
    need(sorted(x[0] for x in sections) == ['cloud-backup', 'device-transfer'], 'TRANSFER_SECTIONS')
    for _, body in sections:
        exclusions = re.findall(r'E: exclude\b([\s\S]*?)(?=E:|\Z)', body)
        domains = []
        for entry in exclusions:
            domain = re.search(r'A: domain(?:\([^)]*\))?="([^"]+)"', entry)
            path = re.search(r'A: path(?:\([^)]*\))?="([^"]+)"', entry)
            need(domain and path and path[1] == '.', 'TRANSFER_PATH')
            domains.append(domain[1])
        need(sorted(domains) == ['database', 'external', 'file', 'root', 'sharedpref'], 'TRANSFER_EXCLUSIONS')


def check_assets(names, abi):
    need(f'lib/{abi}/libflutter.so' in names, 'TARGET_ABI')
    need(not any(n.lower().endswith(('.env', 'config/dev.json', 'secrets.json',
        'service-account.json', '.p12', '.jks', '.keystore')) for n in names), 'CREDENTIAL_LIKE_ASSET')


def inspect(apk, output, abi):
    apk = Path(apk).resolve(strict=True)
    need(apk.is_file() and apk.suffix == '.apk' and apk.stat().st_size <= 512 * 1024 * 1024, 'APK_FILE')
    def run(args):
        p = subprocess.run(args, capture_output=True, timeout=90)
        need(p.returncode == 0, 'INSPECTION_TOOL')
        return p.stdout.decode('utf-8', errors='replace')
    badging = run([str(TOOLS/'aapt2.exe'), 'dump', 'badging', str(apk)])
    manifest = run([str(TOOLS/'aapt2.exe'), 'dump', 'xmltree', str(apk), '--file', 'AndroidManifest.xml'])
    rules = run([str(TOOLS/'aapt2.exe'), 'dump', 'xmltree', str(apk), '--file', 'res/xml/food_dev_data_extraction_rules.xml'])
    signature = run([str(JAVA), '-jar', str(TOOLS/'lib/apksigner.jar'), 'verify', '--verbose', '--print-certs', str(apk)])
    value = parse(badging, manifest, signature, rules)
    with zipfile.ZipFile(apk) as archive:
        check_assets(archive.namelist(), abi)
    value.update(apk=str(apk), apk_sha256=digest(apk), size_bytes=apk.stat().st_size,
        required_abi=abi, tools_sha256={str(p): digest(p) for p in [JAVA, TOOLS/'aapt2.exe', TOOLS/'lib/apksigner.jar']},
        limitations=['asset names are not proof that compiled code contains no secret',
            'bind exact source/command/defines in build receipt; manifest cannot prove Dart gates',
            'no APK launch/device/network test performed'])
    with Path(output).open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2)
        stream.write('\n')
    return value


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--abi', required=True, choices=['x86_64', 'arm64-v8a'])
    args = parser.parse_args()
    try:
        inspect(args.apk, args.output, args.abi)
        print('PASS_PACKAGING_ONLY_NOT_RUNTIME')
    except CandidateCheckFailure as error:
        print('CANDIDATE_APK_INSPECTION_STOP:' + str(error))
        raise SystemExit(2)
    except Exception as error:
        print('CANDIDATE_APK_INSPECTION_STOP:' + type(error).__name__)
        raise SystemExit(2)
