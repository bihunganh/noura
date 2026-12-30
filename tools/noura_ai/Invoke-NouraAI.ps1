# NOURA v2: bounded developer/reviewer loop. No global policy/config changes.
[CmdletBinding()]
param(
  [ValidateSet('Preflight','Audit','Implement')][string]$Mode = 'Preflight',
  [string]$RepoPath = '',
  [string]$TaskPath = '',
  [string]$PythonPath = '',
  [string]$RunRoot = '',
  [ValidateRange(30,1800)][int]$AgentTimeoutSeconds = 900
)
$ErrorActionPreference = 'Stop'
if (-not $RepoPath) { $RepoPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..')) }
if (-not $TaskPath) { $TaskPath = Join-Path $RepoPath 'docs\ai\CURRENT_TASK.json' }
if (-not $PythonPath) { $PythonPath = (Get-Command python -ErrorAction Stop).Source }
$runnerArgs = @('-B', (Join-Path $PSScriptRoot 'runner.py'), '--mode', $Mode,
  '--repo', $RepoPath, '--task', $TaskPath, '--agent-timeout', $AgentTimeoutSeconds)
if ($RunRoot) { $runnerArgs += @('--run-root', $RunRoot) }
& $PythonPath @runnerArgs
exit $LASTEXITCODE
