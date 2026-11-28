[CmdletBinding()]
param(
    [string]$RepoPath,
    [string]$RunsRoot,
    [string]$LegacyRoot,
    [ValidateRange(0, 65535)][int]$Port = 8767
)

$ErrorActionPreference = 'Stop'
$python = Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$pythonArgs = @()
if (-not $python) {
    $python = Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $pythonArgs += '-3'
}
if (-not $python) {
    throw 'Python 3.10+ is required. No software was installed.'
}
$pythonArgs += @('-B', (Join-Path $PSScriptRoot 'server.py'), '--port', "$Port")
if ($RepoPath) { $pythonArgs += @('--repo', $RepoPath) }
if ($RunsRoot) { $pythonArgs += @('--runs-root', $RunsRoot) }
if ($LegacyRoot) { $pythonArgs += @('--legacy-root', $LegacyRoot) }
Write-Host 'NOURA Dashboard | Mo dia chi ben duoi. Nhan Ctrl+C de dung.'
& $python.Source @pythonArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
