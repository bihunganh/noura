param(
    [Parameter(Mandatory=$true)][string]$ApkPath,
    [Parameter(Mandatory=$true)][string]$ExpectedSha256,
    [Parameter(Mandatory=$true)][string]$EvidenceDirectory,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
$adb = 'C:/Android/Sdk/platform-tools/adb.exe'
$aapt = 'C:/Android/Sdk/build-tools/36.0.0/aapt.exe'
$resolvedApk = (Resolve-Path -LiteralPath $ApkPath).Path
$digest = (Get-FileHash -LiteralPath $resolvedApk -Algorithm SHA256).Hash.ToLowerInvariant()
if ($digest -ne $ExpectedSha256.ToLowerInvariant()) { throw 'APK digest mismatch; no device mutation' }
$badging = & $aapt dump badging $resolvedApk
if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect APK; no device mutation' }
$packageLine = @($badging | Where-Object { $_ -like 'package:*' })
if ($packageLine.Count -ne 1 -or
    $packageLine[0] -notmatch "^package: name='com\.example\.noura\.workoutdev' versionCode='400[678]' ") {
    throw 'APK is not the approved isolated Workout package/version; no device mutation'
}
if ($VerifyOnly) { Write-Output 'PASS isolated package and digest; no install'; exit 0 }
$before = @(& $adb -s emulator-5554 shell dumpsys package com.example.noura |
    Select-String 'versionCode=|lastUpdateTime=|firstInstallTime=|signatures=' |
    ForEach-Object { $_.Line.Trim() })
if ($before.Count -lt 4 -or -not ($before -match 'versionCode=4003 ')) {
    throw 'Original 4003 baseline unavailable; no install'
}
# Direct adb has no Flutter uninstall-and-retry fallback. Never pass -d or clear data.
& $adb -s emulator-5554 install -r $resolvedApk
if ($LASTEXITCODE -ne 0) { throw 'Install failed; do not uninstall or retry automatically' }
$after = @(& $adb -s emulator-5554 shell dumpsys package com.example.noura |
    Select-String 'versionCode=|lastUpdateTime=|firstInstallTime=|signatures=' |
    ForEach-Object { $_.Line.Trim() })
if (($after -join "`n") -ne ($before -join "`n")) { throw 'Original application package metadata changed' }
@{apk=$resolvedApk;sha256=$digest;package=$packageLine[0];
    device='emulator-5554';original_before=$before;original_after=$after;
    no_uninstall=$true;no_clear=$true} | ConvertTo-Json -Depth 4 |
    Set-Content -LiteralPath (Join-Path $EvidenceDirectory 'isolated-install.json')
Write-Output 'PASS isolated install; original 4003 package metadata preserved'
