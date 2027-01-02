#Requires -Version 5.1
<#
.SYNOPSIS
  Give one bot its own Claude Code plugins (BOT_PLUGINS in config.env), and no other bot.

.DESCRIPTION
  The Windows version of what install.sh does for BOT_PLUGINS. Run it again to update.
  Works on Windows PowerShell 5.1 and PowerShell 7.

  Orca starts a bot's Claude in the bot's own folder, so a plugin installed there with
  --scope local loads for that bot only: its skills, hooks and MCP servers. The folder is found
  by the name in its bot.json. A bot that does not exist yet is skipped. No other bot's folder is
  touched; adding a marketplace records it in your Claude Code settings.

  A version older than the one a BOT_PLUGINS line asks for is reported, with the marketplace pin
  behind it. If you change the pin, the next run adds the marketplace again at that tag.

.PARAMETER Config
  The config.env to read. Default: the one in the factory folder this script is in.

.PARAMETER HomeDir
  Your home folder, where .orca and .claude are. Only change it for tests.

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$HOME\orca-software-factory\scripts\orca-bot-plugins.ps1"
#>
[CmdletBinding()]
param(
  [string]$Config = (Join-Path (Split-Path -Parent $PSScriptRoot) 'config.env'),
  [string]$HomeDir = $HOME
)

$ErrorActionPreference = 'Stop'

function Say([string]$Message) { Write-Host "orca-bot-plugins: $Message" }

function Stop-Setup([string]$Message) {
  [Console]::Error.WriteLine("orca-bot-plugins: $Message")
  exit 1
}

# The value of a NAME="..." setting (it may span lines), or $null when config.env has no such line.
function Get-Setting([string]$Text, [string]$Name) {
  $m = [regex]::Match($Text, '(?ms)^' + $Name + '="(.*?)"')
  if (-not $m.Success) { return $null }
  return $m.Groups[1].Value
}

# A file of Claude Code's under ~\.claude, as an object, or $null.
function Read-ClaudeJson([string]$Relative) {
  $file = Join-Path (Join-Path $HomeDir '.claude') $Relative
  if (-not (Test-Path -LiteralPath $file)) { return $null }
  try { return ([System.IO.File]::ReadAllText($file) | ConvertFrom-Json) } catch { return $null }
}

# A folder as it can be pasted into PowerShell.
function Format-Quoted([string]$Path) { return "'" + $Path.Replace("'", "''") + "'" }

# A variable set to nothing would stay set (and empty) on newer PowerShell, so a $null one is removed.
function Set-EnvironmentValue([string]$Name, $Value) {
  if ($null -eq $Value) { Remove-Item -LiteralPath "Env:$Name" -ErrorAction SilentlyContinue }
  else { [System.Environment]::SetEnvironmentVariable($Name, $Value) }
}

function Get-BotFolder([string]$Name) {
  $bots = Join-Path (Join-Path $HomeDir '.orca') 'bots'
  if (-not (Test-Path -LiteralPath $bots)) { return $null }
  foreach ($dir in Get-ChildItem -LiteralPath $bots -Directory) {
    $file = Join-Path $dir.FullName 'bot.json'
    if (-not (Test-Path -LiteralPath $file)) { continue }
    try { $bot = [System.IO.File]::ReadAllText($file) | ConvertFrom-Json } catch { continue }
    if ($bot.name -ceq $Name) { return $dir.FullName }
  }
  return $null
}

# Runs claude and returns $true when it succeeded. Its output goes to the screen.
function Invoke-Claude([string[]]$ClaudeArgs, [string]$Folder = '') {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  if ($Folder) { Push-Location -LiteralPath $Folder }
  try {
    $global:LASTEXITCODE = 0
    # Nothing on stdin, so a confirmation that needs a person fails instead of waiting.
    $null | & claude plugin @ClaudeArgs 2>&1 | ForEach-Object { Write-Host $_ }
    return ($LASTEXITCODE -eq 0)
  } finally {
    if ($Folder) { Pop-Location }
    $ErrorActionPreference = $old
  }
}

function Get-MarketplacePin([string]$Name) {
  $ref = (Read-ClaudeJson 'settings.json').extraKnownMarketplaces.$Name.source.ref
  if (-not $ref) { $ref = (Read-ClaudeJson (Join-Path 'plugins' 'known_marketplaces.json')).$Name.source.ref }
  return $ref
}

# Added to Claude Code (not only declared in your settings) and at the version your settings pin.
function Test-MarketplaceCurrent([string]$Name) {
  $known = (Read-ClaudeJson (Join-Path 'plugins' 'known_marketplaces.json')).$Name
  if (-not $known) { return $false }
  $pin = (Read-ClaudeJson 'settings.json').extraKnownMarketplaces.$Name.source.ref
  return ((-not $pin) -or ($pin -ceq $known.source.ref))
}

function Get-PinNote([string]$Name) {
  $ref = Get-MarketplacePin $Name
  if (-not $ref) { return '' }
  return " Your Claude Code pins $Name to ${ref}: change that ref under extraKnownMarketplaces in ~\.claude\settings.json (it also applies to your own projects that use this marketplace), then run this again."
}

# -- Settings --
if (-not (Test-Path -LiteralPath $Config)) { Stop-Setup "no config.env at $Config. Run: Copy-Item config.example.env config.env, then fill it in." }
$text = ([System.IO.File]::ReadAllText($Config)) -replace "`r", ''
$setting = Get-Setting $text 'BOT_PLUGINS'
if ($null -eq $setting) {
  Say "no BOT_PLUGINS line in config.env, so no bot got its own plugins (the Architect's cloud skills, hook and servers): copy that line from config.example.env, and add cloud-agent-skills to SKILL_MARKETPLACES"
  exit 0
}
$shared = @(("$(Get-Setting $text 'SKILL_PLUGINS')" -split '\s+') | Where-Object { $_ })
$sources = @{}
foreach ($pair in (("$(Get-Setting $text 'SKILL_MARKETPLACES')" -split '\s+') | Where-Object { $_ })) {
  $name, $repo = $pair -split '=', 2
  $sources[$name] = $repo
}
$lines = @()
foreach ($line in ($setting -split "`n")) {
  if (-not $line.Trim() -or $line.StartsWith('#')) { continue }
  if ($line -notmatch '^[^|]+\|[^|@]+@[^|@]+\|[0-9]+$') { Stop-Setup "BOT_PLUGINS line '$line' must be bot|plugin@marketplace|oldest-major-version" }
  $bot, $entry, $min = $line -split '\|'
  if ($shared -ccontains $entry) { Stop-Setup "BOT_PLUGINS plugin '$entry' is also in SKILL_PLUGINS, which gives it to every bot. Remove it from one." }
  $lines += [pscustomobject]@{ Bot = $bot; Entry = $entry; Min = [int]$min }
}
if ($lines.Count -eq 0) { exit 0 }

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { Stop-Setup 'Claude Code not found. Install it from https://code.claude.com, sign in, then run this again. Nothing was changed.' }
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Say "warning: Node.js not found. The Architect's Azure hook runs on Node.js: without it nothing is blocked. Install it from https://nodejs.org"
}

# -- Plugins --
# claude runs without CLAUDE_CONFIG_DIR (an Orca terminal sets it to one of Orca's own profiles), and
# with GitHub's SSH addresses rewritten to HTTPS, as install.sh does.
$claudeEnv = @{
  CLAUDE_CONFIG_DIR = $null
  GIT_CONFIG_COUNT = '2'
  GIT_CONFIG_KEY_0 = 'url.https://github.com/.insteadOf'; GIT_CONFIG_VALUE_0 = 'git@github.com:'
  GIT_CONFIG_KEY_1 = 'url.https://github.com/.insteadOf'; GIT_CONFIG_VALUE_1 = 'ssh://git@github.com/'
}
$saved = @{}
foreach ($key in $claudeEnv.Keys) {
  $saved[$key] = [System.Environment]::GetEnvironmentVariable($key)
  Set-EnvironmentValue $key $claudeEnv[$key]
}
$missing = @()
$refreshed = @()
try {
  foreach ($item in $lines) {
    $bot = $item.Bot; $entry = $item.Entry
    $folder = Get-BotFolder $bot
    if (-not $folder) { if ($missing -cnotcontains $bot) { $missing += $bot }; continue }
    $market = ($entry -split '@')[1]
    if ((Read-ClaudeJson 'settings.json').enabledPlugins.$entry -eq $true) {
      Say "warning: $entry is enabled for your user, so every bot loads it. To keep it to ${bot}: claude plugin disable $entry --scope user"
    }
    if (-not (Test-MarketplaceCurrent $market) -and $sources[$market]) {
      $source = $sources[$market]
      $pin = Get-MarketplacePin $market
      if ($pin) { $source = "$source#$pin" }
      Say "adding marketplace $source"
      if (-not (Invoke-Claude @('marketplace', 'add', $source))) { Say "note: 'claude plugin marketplace add $source' failed; trying the install anyway" }
    }
    if ($refreshed -cnotcontains $market) {
      $refreshed += $market
      if (-not (Invoke-Claude @('marketplace', 'update', $market))) { Say "warning: could not refresh marketplace $market; updating from what is already downloaded" }
    }
    # Installing what is already installed succeeds and changes nothing; only the update moves a version.
    if (-not (Invoke-Claude @('install', $entry, '--scope', 'local') $folder)) {
      $hint = ''
      if (-not $sources[$market]) { $hint = " If '$market' isn't a marketplace Claude Code already knows, add it to SKILL_MARKETPLACES in config.env as $market=owner/repo, then run this again." }
      Say "warning: could not install $entry for $bot.$hint$(Get-PinNote $market)"
      Say "  by hand: cd $(Format-Quoted $folder); claude plugin install $entry --scope local"
      continue
    }
    if (-not (Invoke-Claude @('update', $entry, '--scope', 'local') $folder)) {
      Say "warning: update failed for $entry of $bot. To try by hand: cd $(Format-Quoted $folder); claude plugin update $entry --scope local"
    }
    $record = @((Read-ClaudeJson (Join-Path 'plugins' 'installed_plugins.json')).plugins.$entry) |
      Where-Object { $_.scope -eq 'local' -and $_.projectPath -and $_.projectPath.Replace('\', '/').TrimEnd('/') -eq $folder.Replace('\', '/').TrimEnd('/') } |
      Select-Object -First 1
    $version = "$($record.version)"
    if ($version -notmatch '^([0-9]+)\.') {
      Say "warning: could not tell which version of $entry $bot has ($(if ($version) { $version } else { 'none recorded' })); it needs $($item.Min) or newer"
    } elseif ([int]$Matches[1] -lt $item.Min) {
      Say "warning: $bot has $entry $version, older than the version $($item.Min) it needs.$(Get-PinNote $market)"
    } else {
      Say "$bot has $entry $version (a new chat loads it)"
    }
  }
} finally {
  foreach ($key in $claudeEnv.Keys) { Set-EnvironmentValue $key $saved[$key] }
}
if ($missing.Count -gt 0) {
  Say "bots not created in Orca yet: $($missing -join ', '). Create them, then run this again."
}
