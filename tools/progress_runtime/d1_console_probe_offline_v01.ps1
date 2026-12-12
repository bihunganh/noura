param([Parameter(Mandatory=$true)][string]$ProbeRoot, [switch]$Child)
$ErrorActionPreference = 'Stop'
$nouraPhase = 'ROOT'
function Get-NouraSha256([string]$FilePath) {
    # No dependency on the optional Get-FileHash function/module autoload.
    $nouraFile = [IO.File]::OpenRead($FilePath)
    $nouraAlgorithm = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($nouraAlgorithm.ComputeHash($nouraFile)).Replace('-','').ToLowerInvariant() }
    finally { $nouraFile.Dispose(); $nouraAlgorithm.Dispose() }
}
# Synthetic metadata only. No Read-Host, credentials, provider worker or network.
try {
    $nouraRoot = [IO.Path]::GetFullPath($ProbeRoot).TrimEnd('\')
    $nouraTemp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ([IO.Path]::GetDirectoryName($nouraRoot) -ine $nouraTemp -or
        [IO.Path]::GetFileName($nouraRoot) -notlike 'noura-d1-integrated-SYNTHETIC-*') { throw 'root' }
    $nouraPhase = 'INTENT'
    $nouraIntentPath = Join-Path $nouraRoot 'offline-probe-intent.json'
    $nouraIntent = [IO.File]::ReadAllText($nouraIntentPath) | ConvertFrom-Json
    if ($nouraIntent.kind -ne 'NOURA_SYNTHETIC_ENVIRONMENT_PROBE_V01' -or
        $nouraIntent.root -ine $nouraRoot -or $nouraIntent.key_input -ne $false -or
        $nouraIntent.nonce -notmatch '^[0-9a-f]{32}$' -or $nouraIntent.DEV_calls -ne 0) { throw 'intent' }
    $nouraPhase = 'SOURCE'
    if ((Get-NouraSha256 $PSCommandPath) -ne
        $nouraIntent.wrapper_sha256) { throw 'source' }
    $nouraPhase = 'ENVIRONMENT'
    if ($env:SystemDrive -notmatch '^[A-Za-z]:$' -or $env:SystemDrive -ine $nouraIntent.SystemDrive -or
        $env:SystemRoot -ine $nouraIntent.SystemRoot -or $env:ProgramData -ine $nouraIntent.ProgramData) { throw 'environment' }
    Set-Location -LiteralPath $nouraRoot
    $nouraPhase = 'IDENTITY'
    $nouraSelf = Get-Process -Id $PID
    if ($nouraSelf.Path -ine $nouraIntent.executable) { throw 'executable' }
    $nouraFacts = @{
        pid=$PID; start_ticks=$nouraSelf.StartTime.ToUniversalTime().Ticks.ToString()
        executable=$nouraSelf.Path; SystemDrive=$env:SystemDrive; SystemRoot=$env:SystemRoot
        ProgramData=$env:ProgramData; input_read=$false
        expanded_cache_path=[Environment]::ExpandEnvironmentVariables('%SystemDrive%/ProgramData/Microsoft/Windows/Caches')
        intent_sha256=(Get-NouraSha256 $nouraIntentPath)
    }
    $nouraChildPath = Join-Path $nouraRoot 'offline-probe-child.json'
    if ($Child) {
        $nouraBytes = [Text.UTF8Encoding]::new($false).GetBytes(($nouraFacts | ConvertTo-Json -Compress))
        $nouraStream = [IO.File]::Open($nouraChildPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $nouraStream.Write($nouraBytes,0,$nouraBytes.Length) } finally { $nouraStream.Dispose() }
        exit 0
    }
    if (Test-Path -LiteralPath $nouraChildPath) { throw 'one shot' }
    $nouraOwnedChild = $null
    try {
        $nouraPhase = 'SPAWN'
        $nouraOwnedChild = Start-Process -FilePath $nouraSelf.Path -ArgumentList @(
            '-NoLogo','-NoProfile','-NonInteractive','-File',('"'+$PSCommandPath+'"'),
            '-ProbeRoot',('"'+$nouraRoot+'"'),'-Child') -WorkingDirectory $nouraRoot -WindowStyle Hidden -PassThru
        $nouraPhase = 'WAIT'
        if (-not $nouraOwnedChild.WaitForExit(15000)) { throw 'bounded child' }
        if ($nouraOwnedChild.ExitCode -ne 0) { throw 'child exit' }
        $nouraPhase = 'CHILD_RESULT'
        $nouraChildFacts = [IO.File]::ReadAllText($nouraChildPath) | ConvertFrom-Json
        if ($nouraChildFacts.pid -ne $nouraOwnedChild.Id) { throw 'child identity' }
        $nouraResult = @{kind='NOURA_SYNTHETIC_ENVIRONMENT_RESULT_V01';nonce=$nouraIntent.nonce;
            outer=$nouraFacts;child=$nouraChildFacts;owned_child_exit=0;DEV_calls=0;key_input=$false}
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        [Console]::WriteLine(($nouraResult | ConvertTo-Json -Depth 5 -Compress))
    } finally {
        if ($null -ne $nouraOwnedChild) {
            if (-not $nouraOwnedChild.HasExited) { $nouraOwnedChild.Kill(); $null=$nouraOwnedChild.WaitForExit(5000) }
            $nouraOwnedChild.Dispose()
        }
    }
    exit 0
} catch {
    [Console]::Error.WriteLine(('SYNTHETIC_ENVIRONMENT_PROBE_REJECTED_NO_RETRY:'+$nouraPhase))
    exit 2
}
