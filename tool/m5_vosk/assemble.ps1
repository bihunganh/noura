param([Parameter(Mandatory=$true)][ValidateRange(1,999)][int]$Attempt)
$ErrorActionPreference='Stop'
$env:FLUTTER_SUPPRESS_ANALYTICS='true'
$env:JAVA_HOME='C:\Program Files\Android\Android Studio\jbr'
$env:ANDROID_HOME='C:\Android\Sdk'
$env:Path="$env:JAVA_HOME\bin;C:\flutter\bin;$env:Path"
$env:CI='true'
$folder=Join-Path $PSScriptRoot "..\..\build\v7102_$Attempt"
$gradle=@(Get-ChildItem "$env:USERPROFILE\.gradle\wrapper\dists\gradle-9.1.0-all\*\gradle-9.1.0\bin\gradle.bat")
if ($gradle.Count -ne 1){ throw 'Gradle 9.1.0 offline required' }
Push-Location -LiteralPath $folder
try {
    if (Test-Path 'compile.log') {throw 'Stage a fresh attempt'}
    $inventory=Get-Content -Raw inputs.json | ConvertFrom-Json -AsHashtable
    foreach ($pair in $inventory.GetEnumerator()) {
        if ((Get-FileHash -LiteralPath $pair.Key).Hash -ne $pair.Value){throw 'Stage changed'}
    }
    flutter.bat pub get --offline --enforce-lockfile *> pub.log
    if($LASTEXITCODE -ne 0){throw 'See pub.log'}
    $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('NOURA_M5_STT_CHECK=true'))
    & $gradle[0].FullName --offline --no-daemon --max-workers=2 '-Dorg.gradle.jvmargs=-Xmx1800m -XX:MaxMetaspaceSize=650m -XX:ActiveProcessorCount=2' '-Pkotlin.compiler.execution.strategy=in-process' -p android '-PassistantDevelopment=true' '-Ptarget=lib/main_m5_voice_check.dart' '-Ptarget-platform=android-arm64' "-Pdart-defines=$encoded" :app:assembleDebug *> compile.log
    if ($LASTEXITCODE -ne 0) {throw 'See compile.log'}
    Get-FileHash 'build/app/outputs/apk/debug/app-debug.apk'
} finally {
    Pop-Location
}
