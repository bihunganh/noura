param([switch]$LaunchConsole, [switch]$Probe, [string]$RunId, [string]$ProbeRoot)
$ErrorActionPreference = 'Stop'
$nouraRepo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$nouraPython = 'C:/Python314/python.exe'
$nouraOperator = Join-Path $PSScriptRoot 'media_dev_d2_console.py'
if ($Probe) {
    & $nouraPython -B $nouraOperator --probe --probe-root $ProbeRoot
    exit $LASTEXITCODE
}
if ($RunId -notmatch '^[0-9a-f-]{36}$') { throw 'D2 metadata rejected' }
if ($LaunchConsole) {
    try {
        & $nouraPython -B $nouraOperator --claim-launch --run-id $RunId
        if ($LASTEXITCODE -ne 0) { throw 'D2 one-shot rejected' }
        $nouraHostExe = (Get-Process -Id $PID).Path
        # Visible only for the future explicitly approved private-input window.
        $nouraConsole = Start-Process -FilePath $nouraHostExe -ArgumentList @('-NoLogo','-NoProfile','-NoExit','-File',('"' + $PSCommandPath + '"'),'-RunId',$RunId) -WorkingDirectory $nouraRepo -WindowStyle Normal -PassThru
        @{console_pid=$nouraConsole.Id; start_ticks=$nouraConsole.StartTime.ToUniversalTime().Ticks.ToString(); executable=$nouraHostExe} | ConvertTo-Json -Compress
        exit 0
    } catch { Write-Error 'D2 launch stopped; preserve claim, no retry.'; exit 2 }
}
$Host.UI.RawUI.WindowTitle = 'NOURA D2 - Private key input'
Set-Location -LiteralPath $nouraRepo
$nouraExit = 2
try {
    Write-Host 'D2 private input only. Wait for the hidden prompt before pasting.'
    Write-Host 'First: project-scoped Management PAT, config READ only. Second: DEV Storage server key.'
    Write-Host 'No automatic DEV request. Keep this window open until postflight finishes.'
    & $nouraPython -B $nouraOperator --worker --run-id $RunId
    $nouraExit = $LASTEXITCODE
} catch { Write-Host 'D2 private worker stopped; details redacted, no retry.' }
& $nouraPython -B $nouraOperator --record-exit --run-id $RunId --exit-code $nouraExit
Write-Host 'D2 worker finished. Do NOT rerun. Preserve claim/result; return for postflight.'
