#Requires -Version 5.1
<#
.SYNOPSIS
  Fast setup for a new Orca worktree of a JS/TS repo (Windows version of orca-worktree-setup.sh).

.DESCRIPTION
  Orca runs a repo's Setup Script when it creates a worktree, with ORCA_ROOT_PATH (the main
  checkout) and ORCA_WORKSPACE_NAME set. Works on Windows PowerShell 5.1 and PowerShell 7.

  Instead of a fresh install in every worktree, this copies the main checkout's node_modules
  when the lockfile is identical. If the lockfile differs, or the main checkout has no
  node_modules, it falls back to an offline-first install with the repo's package manager.
  There is no copy-on-write clone on Windows, so the copy takes disk space and a little time,
  but it is still much faster than an install.

  Also copies git-ignored local files the app needs (.env, .env.*, .mcp.json) and the
  Angular build cache, so the first build in the worktree is warm. Nothing that already
  exists in the worktree is overwritten.

  Copies are never made through links. pnpm and workspace installs fill node_modules with
  junctions that point at absolute folders inside the main checkout. Copying those would tie
  the worktree to the main checkout, so in that case the script installs instead.

  Point each repo's Setup Script in Orca at the project's scripts\worktree-setup.ps1 hand-off,
  which runs this file from the bin folder (default ~\bin).

  Keep the main checkout's dependencies current: the copy is only as fresh as what's installed there.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

function Write-Log([string]$Message) { Write-Output "orca-worktree-setup: $Message" }

function Stop-Setup([string]$Message, [int]$Code = 1) {
  [Console]::Error.WriteLine("orca-worktree-setup: $Message")
  exit $Code
}

$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$comparison = if ($onWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

# Top folder of the git checkout that contains $Path, or '' if there is none.
function Get-GitTop([string]$Path) {
  # Windows PowerShell 5.1 turns a native command's redirected stderr into a terminating
  # error when the error preference is Stop, so relax it here and check the exit code.
  $ErrorActionPreference = 'Continue'
  $top = & git -C $Path rev-parse --show-toplevel 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $top) { return '' }
  return [string]$top
}

# Full path without a trailing slash. Asks git first, so symlinks and forward slashes come
# out the same for both folders.
function Get-RealRoot([string]$Path) {
  $top = Get-GitTop $Path
  if (-not $top) { $top = $Path }
  return [System.IO.Path]::GetFullPath($top).TrimEnd('\', '/')
}

function Test-Link([System.IO.FileSystemInfo]$Item) {
  return (($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Get-RelativePath([string]$Base, [string]$Full) {
  return $Full.Substring($Base.Length).TrimStart('\', '/')
}

# Every directory under $Base (not $Base itself), without going into node_modules, .git,
# .angular or links. The node_modules and .angular folders themselves are listed.
function Get-WalkedDirectories([string]$Base) {
  $found = New-Object System.Collections.Generic.List[string]
  $pending = New-Object System.Collections.Generic.Stack[string]
  $pending.Push($Base)
  while ($pending.Count -gt 0) {
    $current = $pending.Pop()
    foreach ($dir in (Get-ChildItem -LiteralPath $current -Directory -Force)) {
      if (Test-Link $dir) { continue }
      if ($dir.Name -eq '.git') { continue }
      $found.Add($dir.FullName)
      if ($dir.Name -ne 'node_modules' -and $dir.Name -ne '.angular') { $pending.Push($dir.FullName) }
    }
  }
  return $found.ToArray()
}

# Copy a file or folder. Robocopy keeps links as links and survives deep trees on Windows.
function Copy-Entry([string]$Source, [string]$Target, [bool]$IsDirectory) {
  $parent = Split-Path -Parent $Target
  if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  if ($IsDirectory -and $onWindows -and (Get-Command robocopy -ErrorAction SilentlyContinue)) {
    & robocopy $Source $Target /E /SJ /SL /COPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE) copying $Source" }
    return
  }
  if ($IsDirectory) {
    Copy-Item -LiteralPath $Source -Destination $Target -Recurse
  } else {
    Copy-Item -LiteralPath $Source -Destination $Target
  }
}

# True when a node_modules folder holds a link that points at an absolute folder inside $Root.
function Test-LinksIntoRoot([string]$ModulesDir, [string]$Root) {
  $levelOne = @(Get-ChildItem -LiteralPath $ModulesDir -Force)
  $candidates = New-Object System.Collections.Generic.List[object]
  foreach ($entry in $levelOne) {
    $candidates.Add($entry)
    # Scoped packages live one folder deeper: node_modules\@scope\name
    if ($entry.PSIsContainer -and $entry.Name.StartsWith('@') -and -not (Test-Link $entry)) {
      foreach ($inner in (Get-ChildItem -LiteralPath $entry.FullName -Force)) { $candidates.Add($inner) }
    }
  }
  foreach ($item in $candidates) {
    if (-not (Test-Link $item)) { continue }
    foreach ($target in @($item.Target)) {
      if (-not $target) { continue }
      if ([System.IO.Path]::IsPathRooted($target) -and $target.StartsWith($Root, $comparison)) { return $true }
    }
  }
  return $false
}

if (-not $env:ORCA_ROOT_PATH) {
  Stop-Setup 'ORCA_ROOT_PATH not set: run this from an Orca Setup Script'
}
if (-not (Test-Path -LiteralPath $env:ORCA_ROOT_PATH -PathType Container)) {
  Stop-Setup "ORCA_ROOT_PATH is not a folder: $env:ORCA_ROOT_PATH"
}

$worktreeTop = Get-GitTop (Get-Location).Path
if (-not $worktreeTop) { Stop-Setup 'not inside a git worktree' }
$wt = Get-RealRoot $worktreeTop
$root = Get-RealRoot $env:ORCA_ROOT_PATH

if ([string]::Equals($wt, $root, $comparison)) {
  [Console]::Error.WriteLine('orca-worktree-setup: running in the main checkout, nothing to do')
  exit 0
}

# 1. Dependencies
$lockfile = ''
foreach ($name in @('pnpm-lock.yaml', 'package-lock.json', 'yarn.lock', 'bun.lock', 'bun.lockb')) {
  if (Test-Path -LiteralPath (Join-Path $wt $name) -PathType Leaf) { $lockfile = $name; break }
}

$sameLockfile = $false
if ($lockfile -and (Test-Path -LiteralPath (Join-Path $root $lockfile) -PathType Leaf)) {
  $a = (Get-FileHash -LiteralPath (Join-Path $root $lockfile) -Algorithm SHA256).Hash
  $b = (Get-FileHash -LiteralPath (Join-Path $wt $lockfile) -Algorithm SHA256).Hash
  $sameLockfile = ($a -eq $b)
}

$rootModules = Join-Path $root 'node_modules'
$install = $false
if (-not $lockfile) {
  Write-Log 'no lockfile, skipping dependencies'
} elseif ((Test-Path -LiteralPath $rootModules -PathType Container) -and $sameLockfile) {
  # Same lockfile: copy every node_modules (covers workspaces).
  $modules = @(Get-WalkedDirectories $root | Where-Object { (Split-Path -Leaf $_) -eq 'node_modules' })
  $linked = $modules | Where-Object { Test-LinksIntoRoot $_ $root } | Select-Object -First 1
  if ($linked) {
    Write-Log "$(Get-RelativePath $root $linked) has links into the main checkout, which a copy would keep pointing there: installing"
    $install = $true
  } else {
    $count = 0
    foreach ($dir in $modules) {
      $rel = Get-RelativePath $root $dir
      $target = Join-Path $wt $rel
      if (Test-Path -LiteralPath $target) { continue }
      Copy-Entry $dir $target $true
      $count += 1
    }
    Write-Log "copied $count node_modules folder(s) from the main checkout ($lockfile unchanged)"
  }
} else {
  Write-Log "$lockfile differs from the main checkout or it has no node_modules: installing"
  $install = $true
}

if ($install) {
  $manager = switch ($lockfile) {
    'pnpm-lock.yaml' { 'pnpm' }
    'package-lock.json' { 'npm' }
    'yarn.lock' { 'yarn' }
    default { 'bun' }
  }
  if (-not (Get-Command $manager -ErrorAction SilentlyContinue)) {
    Stop-Setup "$manager not found: install it, or run the install by hand ($lockfile needs $manager)" 127
  }
  Push-Location -LiteralPath $wt
  # Package managers print progress on stderr, which must not stop the script. The exit code is checked below.
  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    switch ($manager) {
      'pnpm' { & pnpm install --frozen-lockfile --prefer-offline }
      'npm' { & npm ci --prefer-offline --no-audit --no-fund }
      'yarn' { & yarn install --frozen-lockfile --prefer-offline }
      'bun' { & bun install --frozen-lockfile }
    }
    $installExit = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
    Pop-Location
  }
  if ($installExit -ne 0) { Stop-Setup "dependency install failed (exit code $installExit)" $installExit }
}

# 2. Git-ignored local files and build caches from the main checkout
$copied = 0
$localFolders = @($root) + @(Get-WalkedDirectories $root | Where-Object { (Split-Path -Leaf $_) -ne 'node_modules' })
foreach ($folder in $localFolders) {
  $isAngularCache = ((Split-Path -Leaf $folder) -eq '.angular')
  if ($isAngularCache) {
    # The cache folder is copied whole, once, and never searched.
    $rel = Get-RelativePath $root $folder
    $target = Join-Path $wt $rel
    if (-not (Test-Path -LiteralPath $target)) { Copy-Entry $folder $target $true; $copied += 1 }
    continue
  }
  foreach ($file in (Get-ChildItem -LiteralPath $folder -File -Force | Where-Object { $_.Name -eq '.env' -or $_.Name -like '.env.*' -or $_.Name -eq '.mcp.json' })) {
    $rel = Get-RelativePath $root $file.FullName
    $target = Join-Path $wt $rel
    if (Test-Path -LiteralPath $target) { continue }
    Copy-Entry $file.FullName $target $false
    $copied += 1
  }
}
Write-Log "copied $copied local file(s) and cache folder(s)"

Write-Log "done in $([int][math]::Floor($stopwatch.Elapsed.TotalSeconds))s"

# Native commands above (robocopy returns 1 after a successful copy) leave a nonzero
# $LASTEXITCODE behind. A script that ends normally would hand that to the caller.
exit 0
