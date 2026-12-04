#Requires -Version 5.1
<#
.SYNOPSIS
  Mirror a Claude Code plugin's skills into a folder that Orca bots can use as a skill source.

.DESCRIPTION
  Windows version of orca-skill-sync.sh. Runs once per invocation; the setup guide
  has Task Scheduler repeat it every hour. Works on Windows PowerShell 5.1 and PowerShell 7.

  Orca runs each bot's Claude with its own config folder, so bots never see your global
  plugins. A bot only gets skills from .claude\skills of the projects linked as its skill
  sources. This script copies the plugin's newest installed version (real files, flattened)
  into one such folder and keeps it current.

  Each setting can also come from an environment variable of the same name in capitals
  (PLUGIN, MARKETPLACE, DEST), like the macOS script.

.PARAMETER Plugin
  Plugin name. Default: mattpocock-skills.

.PARAMETER Marketplace
  Marketplace the plugin was installed from. Default: claude-plugins-official.

.PARAMETER Dest
  Folder to mirror into. Default: ~\orca-skills\<Plugin>. Link this folder as a bot's skill source.

.PARAMETER CacheRoot
  Claude Code's plugin cache. Default: ~\.claude\plugins\cache. Only change it for tests.

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$HOME\bin\orca-skill-sync.ps1" -Plugin agent-skills -Marketplace addy-agent-skills
#>
[CmdletBinding()]
param(
  [string]$Plugin = $(if ($env:PLUGIN) { $env:PLUGIN } else { 'mattpocock-skills' }),
  [string]$Marketplace = $(if ($env:MARKETPLACE) { $env:MARKETPLACE } else { 'claude-plugins-official' }),
  [string]$Dest = $(if ($env:DEST) { $env:DEST } else { Join-Path (Join-Path $HOME 'orca-skills') $Plugin }),
  [string]$CacheRoot = (Join-Path (Join-Path (Join-Path $HOME '.claude') 'plugins') 'cache')
)

$ErrorActionPreference = 'Stop'

function Write-Err([string]$Message) {
  [Console]::Error.WriteLine("orca-skill-sync: $Message")
}

# Pad every run of digits so a plain text sort is a numeric sort (1.10.0 sorts after 1.9.0).
function Get-VersionSortKey([string]$Name) {
  $pad = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Value.PadLeft(10, '0') }
  return [regex]::Replace($Name, '\d+', $pad)
}

$cache = Join-Path (Join-Path $CacheRoot $Marketplace) $Plugin

# Newest installed version.
$versions = @()
if (Test-Path -LiteralPath $cache -PathType Container) {
  $versions = @(Get-ChildItem -LiteralPath $cache -Directory | Sort-Object -Property { Get-VersionSortKey $_.Name })
}
if ($versions.Count -eq 0) {
  Write-Err "no installed versions under $cache"
  exit 1
}
$latest = $versions[$versions.Count - 1]

$skills = Join-Path (Join-Path $Dest '.claude') 'skills'
$tmp = "$skills.tmp"
if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

# Build the new mirror next to the old one. Only a complete build replaces it.
$count = 0
try {
  # Every skill at any depth, flattened to .claude\skills\<name>. Sorted by path so the
  # same duplicate always wins.
  $files = @(Get-ChildItem -LiteralPath $latest.FullName -Recurse -File -Filter 'SKILL.md' |
    Sort-Object -Property FullName)
  foreach ($file in $files) {
    $dir = $file.Directory
    $target = Join-Path $tmp $dir.Name
    if (Test-Path -LiteralPath $target) {
      Write-Warning "orca-skill-sync: duplicate skill name '$($dir.Name)', keeping the first"
      continue
    }
    Copy-Item -LiteralPath $dir.FullName -Destination $target -Recurse
    $count += 1
  }
} catch {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  throw
}

if (Test-Path -LiteralPath $skills) { Remove-Item -LiteralPath $skills -Recurse -Force }
Move-Item -LiteralPath $tmp -Destination $skills

if (-not (Test-Path -LiteralPath (Join-Path $Dest '.git'))) {
  & git -C $Dest init -q
  if ($LASTEXITCODE -ne 0) {
    Write-Err "git init failed in $Dest"
    exit 1
  }
}

# UTF-8 without a byte order mark, one line, like the macOS script.
[System.IO.File]::WriteAllText(
  (Join-Path $Dest '.plugin-version'),
  $latest.Name + "`n",
  (New-Object System.Text.UTF8Encoding($false)))

Write-Output "orca-skill-sync: $count skills from $Plugin $($latest.Name) -> $skills"
