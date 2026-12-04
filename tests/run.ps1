#Requires -Version 5.1
# Runs every tests/*.Tests.ps1 in its own PowerShell and exits non-zero if any fails.
# Usage: pwsh tests/run.ps1            (the Windows scripts are tested on PowerShell 7)
$ErrorActionPreference = 'Stop'
$shell = (Get-Process -Id $PID).Path
$failed = 0
foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' | Sort-Object Name) {
  Write-Host $file.Name
  & $shell -NoProfile -File $file.FullName
  if ($LASTEXITCODE -ne 0) { $failed += 1 }
}
if ($failed -gt 0) { Write-Host "$failed test file(s) failed"; exit 1 }
Write-Host "all test files passed"
