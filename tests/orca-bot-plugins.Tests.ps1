# Tests for scripts/orca-bot-plugins.ps1 with a stand-in claude and a temporary home folder.
# Nothing real is installed, and no real bot or Claude Code setting is read or changed.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$repo = Split-Path -Parent $PSScriptRoot
$script = Join-Path (Join-Path $repo 'scripts') 'orca-bot-plugins.ps1'

$defaultConfig = @'
SKILL_PLUGINS="demolab@demolab"
SKILL_MARKETPLACES="demolab=google-gemini/demolab cloud-agent-skills=stratisd-labs/cloud-agent-skills"
BOT_PLUGINS="
# a comment
Architect|azure@cloud-agent-skills|3
Architect|environments@cloud-agent-skills|1
"
'@

# The stand-in: logs each call, and records --scope local installs the way the real CLI does.
#   STUB_FAIL_INSTALL / STUB_FAIL_UPDATE name a plugin whose step fails.
#   STUB_VERSIONS is "azure=2.0.0 environments=1.0.0" (what an install or update gives).
$stub = @'
$line = "claude $($args -join ' ')"
Add-Content -LiteralPath $env:STUB_LOG -Value $line
Add-Content -LiteralPath $env:STUB_LOG -Value "env CLAUDE_CONFIG_DIR=$(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { 'unset' })"
if ($args.Count -lt 3 -or $args[0] -ne 'plugin') { exit 0 }
$verb = $args[1]; $id = $args[2]
if ($verb -ne 'install' -and $verb -ne 'update') { exit 0 }
Add-Content -LiteralPath $env:STUB_LOG -Value "cwd $((Get-Location).ProviderPath) $line"
if ($verb -eq 'install' -and $id -eq $env:STUB_FAIL_INSTALL) { exit 1 }
if ($verb -eq 'update' -and $id -eq $env:STUB_FAIL_UPDATE) { exit 1 }
$version = '3.0.0'
foreach ($pair in ($env:STUB_VERSIONS -split ' ')) { $n, $v = $pair -split '=', 2; if ($n -eq ($id -split '@')[0]) { $version = $v } }
$dir = Join-Path (Join-Path $env:STUB_HOME '.claude') 'plugins'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$file = Join-Path $dir 'installed_plugins.json'
$entries = @()
if (Test-Path -LiteralPath $file) { $entries = @((Get-Content -LiteralPath $file -Raw | ConvertFrom-Json).records) }
$cwd = (Get-Location).ProviderPath
$entries = @($entries | Where-Object { -not ($_.id -eq $id -and $_.projectPath -eq $cwd) })
$entries += [pscustomobject]@{ id = $id; projectPath = $cwd; version = $version }
$plugins = @{}
foreach ($e in $entries) { $plugins[$e.id] = @($plugins[$e.id]) + [pscustomobject]@{ scope = 'local'; projectPath = $e.projectPath; version = $e.version } | Where-Object { $_ } }
@{ version = 2; plugins = $plugins; records = $entries } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file
exit 0
'@

# A fresh sandbox: a home folder, a config.env and the stand-in claude on PATH.
function New-Sandbox([string]$Config = $defaultConfig) {
  $w = New-TestDir
  # The real path, as the stand-in claude sees its folder (macOS puts the temp folder behind a link).
  if (-not (Test-OnWindows)) { $w = (& /bin/sh -c "cd '$w' && pwd -P") }
  New-File (Join-Path (Join-Path $w 'stub') 'claude.ps1') $stub
  New-File (Join-Path $w 'config.env') $Config
  New-File (Join-Path $w 'log') ''
  New-Item -ItemType Directory -Path (Join-Path $w 'home') | Out-Null
  return $w
}

function Add-Bot($W, [string]$Folder, [string]$Name) {
  New-File (Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $W 'home') '.orca') 'bots') $Folder) 'bot.json') "{`"name`":`"$Name`"}"
}

function Get-BotDir($W, [string]$Folder) { return (Join-Path (Join-Path (Join-Path (Join-Path $W 'home') '.orca') 'bots') $Folder) }

function Set-Settings($W, [string]$Json) { New-File (Join-Path (Join-Path (Join-Path $W 'home') '.claude') 'settings.json') $Json }

function Set-KnownMarketplaces($W, [string]$Json) {
  New-File (Join-Path (Join-Path (Join-Path (Join-Path $W 'home') '.claude') 'plugins') 'known_marketplaces.json') $Json
}

function Invoke-Setup($W, [hashtable]$Environment = @{}, [string]$Path = '') {
  $env1 = @{
    PATH = $(if ($Path) { $Path } else { (Join-Path $W 'stub') + [System.IO.Path]::PathSeparator + $env:PATH })
    STUB_LOG = (Join-Path $W 'log'); STUB_HOME = (Join-Path $W 'home')
    STUB_FAIL_INSTALL = ''; STUB_FAIL_UPDATE = ''; STUB_VERSIONS = 'azure=3.0.0 environments=1.0.0'
  }
  foreach ($key in $Environment.Keys) { $env1[$key] = $Environment[$key] }
  return Invoke-Script $script @('-Config', (Join-Path $W 'config.env'), '-HomeDir', (Join-Path $W 'home')) $env1
}

function Get-Log($W) { return [System.IO.File]::ReadAllText((Join-Path $W 'log')) }

Test-Case 'installs and updates both plugins in the Architect folder, found by its name, for that folder only' {
  $w = New-Sandbox
  Add-Bot $w 'planner' 'Planner'; Add-Bot $w 'some-folder' 'Architect'
  $before = Get-ChildItem -LiteralPath (Get-BotDir $w 'planner') -Recurse | ForEach-Object { $_.FullName }
  Set-Settings $w '{"enabledPlugins":{"demolab@demolab":true}}'
  $r = Invoke-Setup $w @{ CLAUDE_CONFIG_DIR = '/some/orca/profile' }
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  $log = Get-Log $w
  $dir = Get-BotDir $w 'some-folder'
  foreach ($p in 'azure', 'environments') {
    Assert-True ($log.Contains("cwd $dir claude plugin install $p@cloud-agent-skills --scope local")) "no local install of $p in the Architect folder: $log"
    Assert-True ($log.Contains("cwd $dir claude plugin update $p@cloud-agent-skills --scope local")) "no update of $p"
    Assert-True (-not $log.Contains("plugin install $p@cloud-agent-skills --scope user")) "$p installed for the user"
  }
  Assert-True (-not $log.Contains('/some/orca/profile')) 'CLAUDE_CONFIG_DIR reached claude'
  Assert-True ($log.Contains('claude plugin marketplace add stratisd-labs/cloud-agent-skills')) 'marketplace not added'
  Assert-Match $r.Out 'Architect has azure@cloud-agent-skills 3\.0\.0' 'report'
  Assert-True ($r.Out -notmatch 'older than') 'a current version is reported as old'
  Assert-Equal ((Get-ChildItem -LiteralPath (Get-BotDir $w 'planner') -Recurse | ForEach-Object { $_.FullName }) -join ',') ($before -join ',') 'the Planner folder changed'
  Assert-Equal ([System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $w 'home') '.claude') 'settings.json'))) '{"enabledPlugins":{"demolab@demolab":true}}' 'user settings changed'
}

Test-Case 'a second run succeeds and records each plugin once' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  [void](Invoke-Setup $w)
  $r = Invoke-Setup $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  $d = Get-Content -LiteralPath (Join-Path (Join-Path (Join-Path (Join-Path $w 'home') '.claude') 'plugins') 'installed_plugins.json') -Raw | ConvertFrom-Json
  Assert-Equal @($d.records).Count 2 'records'
}

Test-Case 'skips cleanly when the bot does not exist yet, and says which' {
  $w = New-Sandbox
  Add-Bot $w 'planner' 'Planner'
  $r = Invoke-Setup $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal (Get-Log $w) '' 'claude was called'
  Assert-Match $r.Out 'bots not created in Orca yet: Architect\.' 'skip report'
}

Test-Case 'reports an old pinned version and the plugin the pin lacks, without changing the pin' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  $pin = '{"extraKnownMarketplaces":{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills","ref":"azure--v2.0.0"}}}}'
  Set-Settings $w $pin
  $r = Invoke-Setup $w @{ STUB_VERSIONS = 'azure=2.0.0'; STUB_FAIL_INSTALL = 'environments@cloud-agent-skills' }
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Match $r.Out 'warning: Architect has azure@cloud-agent-skills 2\.0\.0, older than the version 3 it needs' 'old version'
  Assert-Match $r.Out 'pins cloud-agent-skills to azure--v2\.0\.0' 'pin'
  Assert-Match $r.Out 'warning: could not install environments@cloud-agent-skills for Architect' 'missing plugin'
  Assert-True ((Get-Log $w).Contains('claude plugin marketplace add stratisd-labs/cloud-agent-skills#azure--v2.0.0')) 'marketplace not added at the pin'
  Assert-Equal ([System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $w 'home') '.claude') 'settings.json'))) $pin 'pin changed'
}

Test-Case 'adds the marketplace again only when the pin changed' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  Set-KnownMarketplaces $w '{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills","ref":"azure--v2.0.0"}}}'
  [void](Invoke-Setup $w)
  Assert-True (-not (Get-Log $w).Contains('marketplace add stratisd-labs')) 'added although already added'
  Set-Settings $w '{"extraKnownMarketplaces":{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills","ref":"azure--v3.0.0"}}}}'
  [void](Invoke-Setup $w)
  Assert-True ((Get-Log $w).Contains('claude plugin marketplace add stratisd-labs/cloud-agent-skills#azure--v3.0.0')) 'not added again'
}

Test-Case 'a failed update warns and still checks the version' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w @{ STUB_FAIL_UPDATE = 'azure@cloud-agent-skills'; STUB_VERSIONS = 'azure=2.0.0 environments=1.0.0' }
  Assert-Match $r.Out 'warning: update failed for azure@cloud-agent-skills' 'update warning'
  Assert-Match $r.Out 'older than the version 3 it needs' 'version check'
}

Test-Case 'warns when the plugin is enabled for the user, so every bot loads it' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  Set-Settings $w '{"enabledPlugins":{"azure@cloud-agent-skills":true}}'
  $r = Invoke-Setup $w
  Assert-Match $r.Out 'warning: azure@cloud-agent-skills is enabled for your user, so every bot loads it' 'warning'
}

Test-Case 'says to add the marketplace to SKILL_MARKETPLACES when it is not listed' {
  $w = New-Sandbox ($defaultConfig -replace ' cloud-agent-skills=stratisd-labs/cloud-agent-skills', '')
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w @{ STUB_FAIL_INSTALL = 'azure@cloud-agent-skills' }
  Assert-Match $r.Out 'add it to SKILL_MARKETPLACES in config\.env as cloud-agent-skills=owner/repo' 'hint'
}

Test-Case 'gives no such hint when the marketplace is listed' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w @{ STUB_FAIL_INSTALL = 'azure@cloud-agent-skills' }
  Assert-True ($r.Out -notmatch 'add it to SKILL_MARKETPLACES') 'hint shown'
}

Test-Case 'a config.env without a BOT_PLUGINS line says what to copy; an empty one says nothing' {
  $w = New-Sandbox 'SKILL_PLUGINS="demolab@demolab"'
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Match $r.Out 'no BOT_PLUGINS line in config\.env, so no bot got its own plugins' 'note'
  Assert-Equal (Get-Log $w) '' 'claude was called'
  $w = New-Sandbox 'BOT_PLUGINS=""'
  $r = Invoke-Setup $w
  Assert-True ($r.Out -notmatch 'no BOT_PLUGINS') 'note for an empty setting'
}

Test-Case 'refuses a plugin also in SKILL_PLUGINS, and a line of the wrong shape' {
  $w = New-Sandbox ($defaultConfig -replace 'SKILL_PLUGINS="', 'SKILL_PLUGINS="azure@cloud-agent-skills ')
  $r = Invoke-Setup $w
  Assert-True ($r.ExitCode -ne 0) 'accepted a duplicate'
  Assert-Match $r.Err 'is also in SKILL_PLUGINS' 'why'
  $w = New-Sandbox 'BOT_PLUGINS="Architect|azure@cloud-agent-skills"'
  $r = Invoke-Setup $w
  Assert-True ($r.ExitCode -ne 0) 'accepted a bad line'
  Assert-Match $r.Err 'must be bot\|plugin@marketplace\|oldest-major-version' 'shape'
}

Test-Case 'reads a config.env saved with Windows line endings' {
  $w = New-Sandbox (($defaultConfig -replace "`r", '') -replace "`n", "`r`n")
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Match $r.Out 'Architect has environments@cloud-agent-skills 1\.0\.0' 'both lines read'
}

Test-Case 'without Node.js it warns that the Azure hook blocks nothing' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  $gitOnly = New-GitOnlyPath (Join-Path $w 'gitonly')
  if (Test-OnWindows) { $system = Join-Path $env:SystemRoot 'System32' } else { $system = '' }
  $path = (@((Join-Path $w 'stub'), $gitOnly, $system) | Where-Object { $_ }) -join [System.IO.Path]::PathSeparator
  if (Get-Command node -ErrorAction SilentlyContinue | Where-Object { $path.Split([System.IO.Path]::PathSeparator) -contains (Split-Path -Parent $_.Source) }) { return }
  $r = Invoke-Setup $w @{} $path
  Assert-Match $r.Out "warning: Node\.js not found. The Architect's Azure hook runs on Node\.js: without it nothing is blocked" 'warning'
}

Test-Case 'without Claude Code it stops before changing anything' {
  $w = New-Sandbox
  Add-Bot $w 'architect' 'Architect'
  $r = Invoke-Setup $w @{} (New-GitOnlyPath (Join-Path $w 'gitonly'))
  Assert-True ($r.ExitCode -ne 0) 'ran without claude'
  Assert-Match $r.Err 'Claude Code not found' 'why'
}

Test-Case 'the Windows guide names the script, the setting and how to remove a plugin' {
  $guide = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'docs') 'windows-setup.md'))
  foreach ($text in @('orca-bot-plugins.ps1', 'BOT_PLUGINS', 'claude plugin uninstall azure@cloud-agent-skills --scope local')) {
    Assert-True ($guide.Contains($text)) "the Windows guide lacks: $text"
  }
}

Complete-Tests
