# Shared helpers for the PowerShell tests. Dot-source this file.
# Plain assertions, no test framework to install. Run everything with: pwsh tests/run.ps1

$script:Failures = 0
$script:Passes = 0

function Test-Case([string]$Name, [scriptblock]$Body) {
  try {
    & $Body
    $script:Passes += 1
    Write-Host "  ok    $Name"
  } catch {
    $script:Failures += 1
    Write-Host "  FAIL  $Name"
    Write-Host "        $($_.Exception.Message)"
  }
}

function Assert-True($Condition, [string]$Message) {
  if (-not $Condition) { throw $Message }
}

function Assert-Equal($Actual, $Expected, [string]$Message) {
  if ($Actual -ne $Expected) { throw "$Message`n        expected: $Expected`n        actual:   $Actual" }
}

function Assert-Match([string]$Actual, [string]$Pattern, [string]$Message) {
  if ($Actual -notmatch $Pattern) { throw "$Message`n        pattern: $Pattern`n        actual:  $Actual" }
}

# True on Windows. ($IsWindows doesn't exist in Windows PowerShell 5.1.)
function Test-OnWindows {
  return [System.IO.Path]::DirectorySeparatorChar -eq '\'
}

# A PATH that holds git and nothing else, so a command the script looks for is missing.
function New-GitOnlyPath([string]$Dir) {
  $git = (Get-Command git).Source
  if (Test-OnWindows) { return (Split-Path -Parent $git) }
  New-Item -ItemType Directory -Path $Dir -Force | Out-Null
  & ln -s $git (Join-Path $Dir 'git')
  return $Dir
}

function New-TestDir {
  $path = Join-Path ([System.IO.Path]::GetTempPath()) ('orca-test-' + [System.Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $path | Out-Null
  return $path
}

function New-File([string]$Path, [string]$Content = 'x') {
  $dir = Split-Path -Parent $Path
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  [System.IO.File]::WriteAllText($Path, $Content)
}

# The PowerShell that is running the tests, so child scripts run on the same edition.
function Get-ThisShell {
  return (Get-Process -Id $PID).Path
}

# Run a script in a child PowerShell. Returns ExitCode, Out and Err.
function Invoke-Script([string]$Path, [string[]]$Arguments = @(), [hashtable]$Environment = @{}, [string]$WorkingDirectory = (Get-Location).Path) {
  $outFile = [System.IO.Path]::GetTempFileName()
  $errFile = [System.IO.Path]::GetTempFileName()
  $saved = @{}
  foreach ($key in $Environment.Keys) {
    $saved[$key] = [System.Environment]::GetEnvironmentVariable($key)
    [System.Environment]::SetEnvironmentVariable($key, $Environment[$key])
  }
  try {
    $argList = @('-NoProfile', '-NonInteractive', '-File', $Path) + $Arguments
    $p = Start-Process -FilePath (Get-ThisShell) -ArgumentList $argList -Wait -PassThru -NoNewWindow -WorkingDirectory $WorkingDirectory `
      -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    return [pscustomobject]@{
      ExitCode = $p.ExitCode
      Out = [System.IO.File]::ReadAllText($outFile)
      Err = [System.IO.File]::ReadAllText($errFile)
    }
  } finally {
    foreach ($key in $Environment.Keys) { [System.Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
  }
}

function Complete-Tests {
  Write-Host ""
  Write-Host "$script:Passes passed, $script:Failures failed"
  if ($script:Failures -gt 0) { exit 1 }
}
