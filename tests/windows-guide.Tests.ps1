# Checks that the Windows guide, README and troubleshooting match the scripts as built.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$repo = Split-Path -Parent $PSScriptRoot
$guide = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'docs') 'windows-setup.md'))
$readme = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'))
$trouble = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'docs') 'troubleshooting.md'))
$changelog = [System.IO.File]::ReadAllText((Join-Path $repo 'CHANGELOG.md'))

Test-Case 'the guide is marked not yet tested on Windows, at the top' {
  Assert-Match (($guide -split "`n" | Select-Object -First 4) -join "`n") 'Not yet tested on Windows' 'banner'
}

Test-Case 'every Windows script in scripts\ is named in the guide, and exists' {
  foreach ($file in Get-ChildItem -LiteralPath (Join-Path $repo 'scripts') -Filter '*.ps1') {
    Assert-True ($guide.Contains($file.Name)) "$($file.Name) is not in the guide"
  }
  foreach ($name in @('orca-skill-sync.ps1', 'orca-worktree-setup.ps1')) {
    Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $repo 'scripts') $name)) "$name does not exist"
  }
}

Test-Case 'the plugins and marketplaces in the guide match SKILL_PLUGINS in config.example.env' {
  $config = [System.IO.File]::ReadAllText((Join-Path $repo 'config.example.env'))
  $m = [regex]::Match($config, 'SKILL_PLUGINS="([^"]+)"')
  Assert-True $m.Success 'SKILL_PLUGINS not found'
  foreach ($entry in ($m.Groups[1].Value -split '\s+')) {
    $plugin, $marketplace = $entry -split '@'
    Assert-True ($guide.Contains("-Plugin $plugin -Marketplace $marketplace")) "no mirror command for $entry"
    Assert-True ($guide.Contains("orca-skill-sync $plugin")) "no scheduled task for $plugin"
  }
}

Test-Case 'the parameters the guide uses exist on the mirror script' {
  $script = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'scripts') 'orca-skill-sync.ps1'))
  foreach ($param in @('Plugin', 'Marketplace', 'CacheRoot')) {
    Assert-True ($script -match "\[string\]\`$$param\b") "-$param is not a parameter of the script"
  }
  Assert-True ($guide.Contains('-Plugin') -and $guide.Contains('-Marketplace')) 'guide uses -Plugin and -Marketplace'
}

Test-Case 'the placeholders in the guide are the ones in the prompts' {
  $found = @()
  foreach ($soul in Get-ChildItem -LiteralPath (Join-Path $repo 'bots') -Recurse -Filter 'SOUL.md') {
    $found += [regex]::Matches([System.IO.File]::ReadAllText($soul.FullName), '\{\{(\w+)\}\}') | ForEach-Object { $_.Value }
  }
  foreach ($placeholder in ($found | Sort-Object -Unique)) {
    Assert-True ($guide.Contains($placeholder)) "$placeholder is in a prompt but not in the guide"
  }
}

Test-Case 'the guide covers every setup step and the first-user checklist' {
  foreach ($heading in @('What you need first', 'Install the skill plugins', 'Put the scripts in your bin folder', 'Run the skill mirror once', 'Task Scheduler', 'Fill in the prompts by hand', 'Create the bots and rooms in Orca', '## Updating', '## Uninstalling', 'First-user checklist')) {
    Assert-True ($guide.Contains($heading)) "missing: $heading"
  }
  foreach ($item in @('Plugin cache found', 'Mirror produced', 'Scheduled task ran', 'Bots list their skills', 'A new worktree was set up')) {
    Assert-True ($guide.Contains($item)) "checklist is missing: $item"
  }
}

Test-Case 'the README links the guide and explains deleting the clone' {
  Assert-True ($readme.Contains('docs/windows-setup.md')) 'README does not link the guide'
  Assert-Match $readme 'If you delete the clone later' 'macOS note'
  Assert-Match $readme 'keep a copy somewhere first' 'config.env advice'
  Assert-True (-not ($readme -match '(?m)^- macOS \(the background jobs use launchd\)\s*$')) 'the macOS-only requirement line is still there'
}

Test-Case 'troubleshooting has the four Windows entries' {
  Assert-True ($trouble.Contains('## Windows')) 'no Windows section'
  foreach ($entry in @('Plugin cache missing', 'The scheduled task doesn', 'Setup Script not found', 'execution policy')) {
    Assert-True ($trouble.Contains($entry)) "missing: $entry"
  }
}

Test-Case 'the CHANGELOG notes Windows support' {
  Assert-Match $changelog 'Windows support' 'entry'
}

Complete-Tests
