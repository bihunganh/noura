param([switch]$M2Idle)
$ErrorActionPreference = 'Stop'
$repo = 'C:\dev\noura-m2-workout-20261202-151651-verified'
$python = 'C:\Python314\python.exe'
$entry = Join-Path $repo 'tools\progress_runtime\issued_time_b2_retry1_runner.py'
Set-Location -LiteralPath $repo
# Current packet is closed: stop before input, bootstrap or any Auth claim.
& $python $entry --launch-check --preflight $env:NOURA_B2R1_APPROVED_PREFLIGHT
if ($LASTEXITCODE -ne 0) {
    Write-Host 'B2 locked or preflight/claim not ready. Return to Codex. No Auth.'
    exit 2
}
# Codex prepares the exact preflight path after approved admin slots. This
# wrapper intentionally requires that path as a future environment-only control
# value; no password/key/email is ever put into a command argument or file.
if (-not $M2Idle -or [string]::IsNullOrWhiteSpace($env:NOURA_B2R1_APPROVED_PREFLIGHT)) {
    Write-Host 'B2 requires current M2-idle acknowledgement and approved preflight.'
    exit 2
}
& $python $entry --live --m2-idle --preflight $env:NOURA_B2R1_APPROVED_PREFLIGHT
$launcherCode = $LASTEXITCODE
Write-Host ('B2 launcher exit code: ' + $launcherCode)
Write-Host 'Do NOT rerun. Preserve claim/result and return to Codex for review/postflight.'
exit $launcherCode
