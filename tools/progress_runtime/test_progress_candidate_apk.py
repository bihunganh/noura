import unittest
import progress_candidate_apk as c

BADGING = """package: name='com.example.noura.progressm3candidate' versionCode='5002'
sdkVersion:'28'
uses-permission: name='android.permission.INTERNET'
launchable-activity: name='com.example.noura.MainActivity'
"""
MANIFEST = """A: android:allowBackup=(type 0x12)0x0
A: android:fullBackupContent=(type 0x12)0x0
A: android:usesCleartextTraffic=(type 0x12)0x0
A: android:debuggable=(type 0x12)0xffffffff
A: android:dataExtractionRules=@0x7f100000
"""
EXCLUSIONS = ''.join(f'E: exclude\n A: domain="{d}"\n A: path="."\n' for d in ['root', 'file', 'database', 'sharedpref', 'external'])
RULES = 'E: cloud-backup\n' + EXCLUSIONS + 'E: device-transfer\n' + EXCLUSIONS
SIGNATURE = 'Verifies\nSigner #1 certificate SHA-256 digest: ' + 'a' * 64 + '\n'


class Tests(unittest.TestCase):
    def test_valid_packaging_is_never_runtime_or_gate_proof(self):
        v = c.parse(BADGING, MANIFEST, SIGNATURE, RULES)
        self.assertIn('PACKAGING_ONLY', v['scope'])
        self.assertNotIn('gate_enabled', v)
        self.assertEqual(v['certificate_sha256'], 'a' * 64)

    def test_current_aapt2_min_sdk_and_expanded_namespace(self):
        badging = BADGING.replace("sdkVersion:'28'", "minSdkVersion:'28'")
        manifest = MANIFEST.replace('android:', 'http://schemas.android.com/apk/res/android:')
        manifest = manifest.replace('=(type 0x12)0x0', '=false').replace('=(type 0x12)0xffffffff', '=true')
        self.assertEqual(c.parse(badging, manifest, SIGNATURE, RULES)['min_sdk'], 28)

    def test_ambiguous_sdk_declarations_rejected(self):
        with self.assertRaises(ValueError):
            c.parse(BADGING + "minSdkVersion:'27'\n", MANIFEST, SIGNATURE, RULES)

    def test_other_package_or_stale_version_rejected(self):
        for a, b in [('progressm3candidate', 'workoutdev'), ('5002', '5001')]:
            with self.assertRaises(ValueError): c.parse(BADGING.replace(a, b), MANIFEST, SIGNATURE, RULES)

    def test_diagnostic_launcher_and_old_android_rejected(self):
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST + 'ProgressDiagActivity', SIGNATURE, RULES)
        with self.assertRaises(ValueError): c.parse(BADGING.replace("sdkVersion:'28'", "sdkVersion:'27'"), MANIFEST, SIGNATURE, RULES)

    def test_missing_internet_or_broad_photo_permission_rejected(self):
        with self.assertRaises(ValueError): c.parse(BADGING.replace('android.permission.INTERNET', 'other'), MANIFEST, SIGNATURE, RULES)
        for permission in ['READ_MEDIA_IMAGES', 'CAMERA', 'MANAGE_EXTERNAL_STORAGE', 'POST_NOTIFICATIONS']:
            with self.assertRaises(ValueError): c.parse(BADGING + f"uses-permission: name='android.permission.{permission}'\n", MANIFEST, SIGNATURE, RULES)
        with self.assertRaises(ValueError): c.parse(BADGING + "uses-permission-sdk-23: name='android.permission.READ_EXTERNAL_STORAGE'\n", MANIFEST, SIGNATURE, RULES)

    def test_backup_cleartext_or_not_debug_rejected(self):
        for field in ['allowBackup', 'fullBackupContent', 'usesCleartextTraffic']:
            with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST.replace(field + '=(type 0x12)0x0', field + '=(type 0x12)0xffffffff'), SIGNATURE, RULES)
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST.replace('debuggable=(type 0x12)0xffffffff', 'debuggable=(type 0x12)0x0'), SIGNATURE, RULES)

    def test_missing_transfer_exclusion_rejected(self):
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST, SIGNATURE, RULES.replace('E: exclude', '', 1))
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST, SIGNATURE, RULES.replace('domain="database"', 'domain="root"'))
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST, SIGNATURE, RULES.replace('path="."', 'path="photos"', 1))

    def test_failed_signature_or_missing_cert_rejected(self):
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST, 'DOES NOT VERIFY', RULES)
        with self.assertRaises(ValueError): c.parse(BADGING, MANIFEST, 'Verifies\n', RULES)

    def test_wrong_abi_or_credential_asset_rejected(self):
        c.check_assets(['lib/x86_64/libflutter.so'], 'x86_64')
        with self.assertRaises(ValueError): c.check_assets(['lib/x86_64/libflutter.so'], 'arm64-v8a')
        with self.assertRaises(ValueError): c.check_assets(['lib/x86_64/libflutter.so', 'assets/config/dev.json'], 'x86_64')


if __name__ == '__main__':
    unittest.main()
