# Tests for scripts/orca-worktree-setup.ps1 against a fake main checkout and worktree,
# with stubbed package managers.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$setup = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts') 'orca-worktree-setup.ps1'

# Fake package managers on PATH. Each call is logged as "<name> <args> @ <cwd>".
# $STUB_FAIL makes them exit 3. Shell scripts on macOS, .cmd files on Windows.
function New-PackageManagerStubs([string]$Dir) {
  New-Item -ItemType Directory -Path $Dir -Force | Out-Null
  foreach ($name in @('pnpm', 'npm', 'yarn', 'bun')) {
    if (Test-OnWindows) {
      $body = "@echo off`r`necho $name %* @ %CD%>> `"%STUB_LOG%`"`r`nif defined STUB_FAIL exit /b 3`r`nexit /b 0`r`n"
      [System.IO.File]::WriteAllText((Join-Path $Dir "$name.cmd"), $body)
    } else {
      $path = Join-Path $Dir $name
      [System.IO.File]::WriteAllText($path, "#!/bin/sh`necho `"$name `$* @ `$(pwd -P)`" >> `"`$STUB_LOG`"`n[ -n `"`$STUB_FAIL`" ] && exit 3`nexit 0`n")
      & chmod +x $path
    }
  }
}

# A main checkout with a committed lockfile and untracked local files, and a worktree of it.
function New-Repos([string]$Lockfile = 'pnpm-lock.yaml', [bool]$WithModules = $true) {
  $w = New-TestDir
  $main = Join-Path $w 'main'
  $wt = Join-Path $w 'wt'
  New-Item -ItemType Directory -Path $main | Out-Null
  & git -C $main init -q -b main
  if ($Lockfile) { New-File (Join-Path $main $Lockfile) 'lock-v1' }
  New-File (Join-Path $main 'README.md') 'hi'
  & git -C $main add -A
  & git -C $main -c user.name=t -c user.email=t@example.com commit -q -m first
  & git -C $main worktree add -q $wt -b feature
  if ($WithModules) {
    New-File (Join-Path $main 'node_modules/a/index.js') 'main-a'
    New-File (Join-Path $main 'packages/x/node_modules/b/index.js') 'main-b'
    New-File (Join-Path $main 'node_modules/a/node_modules/nested/index.js') 'main-nested'
  }
  New-PackageManagerStubs (Join-Path $w 'bin')
  New-File (Join-Path $w 'calls') ''
  return [pscustomobject]@{ Work = $w; Main = $main; Wt = $wt; Bin = (Join-Path $w 'bin'); Log = (Join-Path $w 'calls') }
}

function Invoke-Setup($R, [hashtable]$Environment = @{}, [string]$In = $null) {
  $env2 = @{
    PATH = $R.Bin + [System.IO.Path]::PathSeparator + $env:PATH
    ORCA_ROOT_PATH = $R.Main
    STUB_LOG = $R.Log
    STUB_FAIL = ''
  }
  foreach ($k in $Environment.Keys) { $env2[$k] = $Environment[$k] }
  if (-not $In) { $In = $R.Wt }
  return Invoke-Script $setup @() $env2 $In
}

function Get-Calls($R) { return ,@(Get-Content -LiteralPath $R.Log | Where-Object { $_ }) }
function Read-Text([string]$Path) { return [System.IO.File]::ReadAllText($Path) }

Test-Case 'fails clearly when ORCA_ROOT_PATH is missing' {
  $r0 = New-Repos
  $r = Invoke-Setup $r0 @{ ORCA_ROOT_PATH = '' }
  Assert-True ($r.ExitCode -ne 0) 'expected a non-zero exit code'
  Assert-Match $r.Err 'ORCA_ROOT_PATH not set: run this from an Orca Setup Script' 'message'
}

Test-Case 'run in the main checkout it does nothing and succeeds' {
  $r0 = New-Repos
  $r = Invoke-Setup $r0 @{} $r0.Main
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Match $r.Err 'running in the main checkout, nothing to do' 'message'
  Assert-Equal (Get-Calls $r0).Count 0 'no package manager call'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Main 'node_modules/a/node_modules/nested/copy'))) 'main is untouched'
}

Test-Case 'same lockfile: copies every node_modules, workspaces included, without installing' {
  $r0 = New-Repos
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'node_modules/a/index.js')) 'main-a' 'root node_modules'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'packages/x/node_modules/b/index.js')) 'main-b' 'workspace node_modules'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'node_modules/a/node_modules/nested/index.js')) 'main-nested' 'nested folders come along inside their node_modules'
  Assert-Equal (Get-Calls $r0).Count 0 'no package manager call'
  Assert-Match $r.Out 'copied 2 node_modules folder\(s\) from the main checkout \(pnpm-lock\.yaml unchanged\)' 'report'
}

Test-Case 'never overwrites a node_modules that already exists' {
  $r0 = New-Repos
  New-File (Join-Path $r0.Wt 'node_modules/a/index.js') 'worktree-own'
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'node_modules/a/index.js')) 'worktree-own' 'existing file kept'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'packages/x/node_modules/b/index.js')) 'main-b' 'the other folder is still copied'
  Assert-Match $r.Out 'copied 1 node_modules folder' 'report'
}

Test-Case 'different lockfile: installs with pnpm, frozen and offline-first, in the worktree' {
  $r0 = New-Repos
  New-File (Join-Path $r0.Wt 'pnpm-lock.yaml') 'lock-v2'
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  $calls = Get-Calls $r0
  Assert-Equal $calls.Count 1 'one package manager call'
  Assert-Match $calls[0] '^pnpm install --frozen-lockfile --prefer-offline\s*@ .*[\\/]wt$' 'pnpm call'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Wt 'node_modules'))) 'nothing copied'
  Assert-Match $r.Out 'pnpm-lock\.yaml differs from the main checkout or it has no node_modules: installing' 'report'
}

Test-Case 'main checkout without node_modules: installs' {
  $r0 = New-Repos 'pnpm-lock.yaml' $false
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Get-Calls $r0).Count 1 'one package manager call'
}

Test-Case 'uses the repo package manager with the same options as the macOS script' {
  $expected = @{
    'package-lock.json' = '^npm ci --prefer-offline --no-audit --no-fund\s*@ '
    'yarn.lock' = '^yarn install --frozen-lockfile --prefer-offline\s*@ '
    'bun.lock' = '^bun install --frozen-lockfile\s*@ '
    'bun.lockb' = '^bun install --frozen-lockfile\s*@ '
  }
  foreach ($lock in $expected.Keys) {
    $r0 = New-Repos $lock $false
    $r = Invoke-Setup $r0
    Assert-Equal $r.ExitCode 0 "$lock exit code (stderr: $($r.Err))"
    $calls = Get-Calls $r0
    Assert-Equal $calls.Count 1 "${lock}: one call"
    Assert-Match $calls[0] $expected[$lock] "$lock call"
  }
}

Test-Case 'a failing install fails the setup with that exit code' {
  $r0 = New-Repos 'package-lock.json' $false
  $r = Invoke-Setup $r0 @{ STUB_FAIL = '1' }
  Assert-Equal $r.ExitCode 3 'exit code'
  Assert-Match $r.Err 'dependency install failed \(exit code 3\)' 'message'
}

Test-Case 'a missing package manager fails clearly with exit code 127' {
  $r0 = New-Repos 'pnpm-lock.yaml' $false
  $r = Invoke-Setup $r0 @{ PATH = (New-GitOnlyPath (Join-Path $r0.Work 'only-git')) }
  Assert-Equal $r.ExitCode 127 'exit code'
  Assert-Match $r.Err 'pnpm not found' 'message'
  Assert-True ($r.Out -notmatch 'done in') 'does not report success'
}

Test-Case 'no lockfile: skips dependencies' {
  $r0 = New-Repos '' $true
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Get-Calls $r0).Count 0 'no package manager call'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Wt 'node_modules'))) 'nothing copied'
  Assert-Match $r.Out 'no lockfile, skipping dependencies' 'report'
}

Test-Case 'copies .env files, .mcp.json and the Angular cache without overwriting' {
  $r0 = New-Repos
  New-File (Join-Path $r0.Main '.env') 'env-main'
  New-File (Join-Path $r0.Main '.env.local') 'env-local'
  New-File (Join-Path $r0.Main 'apps/web/.env.development') 'env-dev'
  New-File (Join-Path $r0.Main 'apps/web/.mcp.json') 'mcp'
  New-File (Join-Path $r0.Main '.angular/cache/17/data.json') 'cache'
  New-File (Join-Path $r0.Main 'apps/web/.angular/cache/y.json') 'cache-web'
  New-File (Join-Path $r0.Main '.envrc') 'not-copied'
  New-File (Join-Path $r0.Main 'node_modules/a/.env') 'inside-modules'
  New-File (Join-Path $r0.Wt '.env.local') 'env-local-worktree'
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Read-Text (Join-Path $r0.Wt '.env')) 'env-main' '.env'
  Assert-Equal (Read-Text (Join-Path $r0.Wt '.env.local')) 'env-local-worktree' 'existing .env.local is kept'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'apps/web/.env.development')) 'env-dev' 'nested .env.*'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'apps/web/.mcp.json')) 'mcp' '.mcp.json'
  Assert-Equal (Read-Text (Join-Path $r0.Wt '.angular/cache/17/data.json')) 'cache' 'Angular cache'
  Assert-Equal (Read-Text (Join-Path $r0.Wt 'apps/web/.angular/cache/y.json')) 'cache-web' 'nested Angular cache'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Wt '.envrc'))) '.envrc is not a match'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Wt 'node_modules/a/.env')) -or (Read-Text (Join-Path $r0.Wt 'node_modules/a/.env')) -eq 'inside-modules') 'files in node_modules are not copied one by one'
  Assert-Match $r.Out 'copied 5 local file\(s\) and cache folder\(s\)' 'report (.env, .env.development, .mcp.json, two caches)'
}

Test-Case 'reports what it did and how long it took' {
  $r0 = New-Repos
  $r = Invoke-Setup $r0
  Assert-Match $r.Out 'orca-worktree-setup: done in \d+s' 'timing line'
}

Test-Case 'links into the main checkout are not copied: it installs instead' {
  $r0 = New-Repos
  # An absolute link into the main checkout (real path, as git reports it): a junction on Windows, which
  # is what pnpm and workspace installs create, a symlink elsewhere.
  $realMain = [System.IO.Path]::GetFullPath((& git -C $r0.Main rev-parse --show-toplevel))
  $link = Join-Path $r0.Main 'node_modules/workspace-x'
  $linkTarget = Join-Path $realMain 'packages/x'
  if (Test-OnWindows) { New-Item -ItemType Junction -Path $link -Target $linkTarget | Out-Null } else { & ln -s $linkTarget $link }
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Get-Calls $r0).Count 1 'installed'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $r0.Wt 'node_modules'))) 'nothing copied'
  Assert-Match $r.Out 'has links into the main checkout' 'report'
}

Test-Case 're-running changes nothing' {
  $r0 = New-Repos
  New-File (Join-Path $r0.Main '.env') 'env-main'
  [void](Invoke-Setup $r0)
  $r = Invoke-Setup $r0
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Match $r.Out 'copied 0 node_modules folder' 'no more node_modules copies'
  Assert-Match $r.Out 'copied 0 local file' 'no more local file copies'
}

Test-Case 'ends with an explicit exit 0 so a stale native exit code is not passed to the caller' {
  $lines = @(Get-Content -LiteralPath $setup | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') })
  Assert-Equal $lines[$lines.Count - 1].Trim() 'exit 0' 'last statement'
}

Complete-Tests
