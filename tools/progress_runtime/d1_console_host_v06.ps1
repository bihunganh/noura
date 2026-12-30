param([switch]$LaunchConsole)
$ErrorActionPreference = 'Stop'
$nouraRepo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$nouraPython = 'C:/Python314/python.exe'
$nouraLauncher = Join-Path $PSScriptRoot 'd1_launcher_v06.py'
if ($LaunchConsole) {
    try {
        $nouraClaim = & $nouraPython $nouraLauncher --claim-spawn
        if ($LASTEXITCODE -ne 0) { throw 'Launch claim rejected' }
        $nouraHostExe = (Get-Process -Id $PID).Path
        $nouraConsole = Start-Process -FilePath $nouraHostExe -ArgumentList @('-NoLogo','-NoProfile','-NoExit','-File',('"' + $PSCommandPath + '"')) -WorkingDirectory $nouraRepo -WindowStyle Normal -PassThru
        @{console_pid=$nouraConsole.Id; started_at=$nouraConsole.StartTime.ToUniversalTime().ToString('o'); executable=$nouraHostExe} | ConvertTo-Json -Compress
        exit 0
    } catch {
        Write-Error 'D1v06 console launch failed; preserve claim, no retry.'
        exit 2
    }
}
$Host.UI.RawUI.WindowTitle = 'NOURA D1v06 - Private key input'
Set-Location -LiteralPath $nouraRepo
$nouraExit = 2
try {
    Write-Host 'D1v06 private input. Do not paste keys into chat. No automatic backend calls.'
    Write-Host 'PAT: noura-dev only; Data API config READ and Storage config READ. No WRITE needed.'
    Write-Host 'Wait for the actual Existing Management PAT (hidden) prompt before pasting any key.'
    Write-Host 'The second hidden prompt takes the existing DEV Storage server key. Keep the console open.'
    & $nouraPython (Join-Path $PSScriptRoot 'd1_deployment_v06.py') --secret-worker
    $nouraExit = $LASTEXITCODE
} catch {
    Write-Host 'D1v06 private worker stopped; details redacted. No retry.'
}
& $nouraPython $nouraLauncher --record-exit --exit-code $nouraExit
Write-Host 'Worker finished. Preserve claim/result. Do NOT rerun. Return to Codex for postflight.'
