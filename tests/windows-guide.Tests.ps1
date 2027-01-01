# Checks that the Windows guide, README and troubleshooting match the scripts as built.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$repo = Split-Path -Parent $PSScriptRoot
$guide = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'docs') 'windows-setup.md'))
$readme = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'))
$trouble = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'docs') 'troubleshooting.md'))
$changelog = [System.IO.File]::ReadAllText((Join-Path $repo 'CHANGELOG.md'))

Test-Case 'the guide says at the top that it was tested on Windows' {
  Assert-Match (($guide -split "`n" | Select-Object -First 4) -join "`n") 'Tested on Windows' 'banner'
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

Test-Case 'the git sources in the guide match SKILL_GIT_SOURCES in config.example.env' {
  $config = [System.IO.File]::ReadAllText((Join-Path $repo 'config.example.env'))
  $m = [regex]::Match($config, 'SKILL_GIT_SOURCES="([^"]+)"')
  Assert-True $m.Success 'SKILL_GIT_SOURCES not found'
  foreach ($pair in ($m.Groups[1].Value -split '\s+')) {
    $name, $url = $pair -split '=', 2
    Assert-True ($guide.Contains("-Plugin $name -GitSource $url")) "no mirror command for $pair"
    Assert-True ($guide.Contains("orca-skill-sync $name")) "no scheduled task for $name"
  }
  Assert-True ($guide.Contains('Node.js')) 'the guide does not mention Node.js 22'
}

Test-Case 'the MCP servers in the guide match BOT_MCP_SERVERS in config.example.env' {
  $config = [System.IO.File]::ReadAllText((Join-Path $repo 'config.example.env'))
  $m = [regex]::Match($config, '(?s)BOT_MCP_SERVERS="(.*?)"')
  Assert-True $m.Success 'BOT_MCP_SERVERS not found'
  $lines = @($m.Groups[1].Value -split "`n" | Where-Object { $_.Trim() -ne '' -and -not $_.Trim().StartsWith('#') })
  Assert-True ($lines.Count -ge 2) 'expected the Reviewer and the Designer server'
  foreach ($line in $lines) {
    $bot, $name, $cmd = $line.Trim() -split '\|', 3
    $cmd = $cmd.Replace('\${STITCH_API_KEY}', '$env:STITCH_API_KEY')
    Assert-True ($guide.Contains("orca bot tools add `"$cmd`" --name $name --bot $bot")) "no manual command for $bot / $name"
  }
}

Test-Case 'the parameters the guide uses exist on the mirror script' {
  $script = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repo 'scripts') 'orca-skill-sync.ps1'))
  foreach ($param in @('Plugin', 'Marketplace', 'CacheRoot', 'GitSource', 'GitCache')) {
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
  foreach ($heading in @('What you need first', 'Install the skill plugins', 'Put the scripts in your bin folder', 'Run the skill mirror once', 'Task Scheduler', 'Fill in the prompts by hand', 'Add the skill folders to Orca as projects', 'Create the bots and rooms in Orca', '## Updating', '## Uninstalling', 'First-user checklist')) {
    Assert-True ($guide.Contains($heading)) "missing: $heading"
  }
  foreach ($item in @('Plugin cache found', 'Mirror produced', 'Scheduled task ran', 'Skill folders added as projects', 'Skill projects linked to each bot', 'Bots list their skills', 'A new worktree was set up')) {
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

Test-Case 'the README and the guide add the skill folders as Orca projects before the bots, in the same order' {
  foreach ($doc in @($readme, $guide)) {
    $add = $doc.IndexOf('Add the skill folders to Orca as projects')
    $bots = $doc.IndexOf('Create the bots')
    Assert-True ($add -ge 0 -and $bots -gt $add) 'the add-as-projects step is missing or comes after the bot step'
    Assert-Match $doc 'not `(~/|)orca-skills`|not `orca-skills` itself|not `~/orca-skills` itself' 'says not to add the parent folder'
    Assert-Match $doc 'no Setup Script and no room' 'projects need no Setup Script or room'
    Assert-Match $doc 'Never edit them' 'never edit'
    Assert-Match $doc 'Do not link `agent-skills` to the Planner|Not `agent-skills`' 'planner warning'
    foreach ($skill in @('to-spec', 'to-tickets', 'grill-with-docs', 'grill-me', 'implement-spec')) {
      Assert-True ($doc.Contains($skill)) "slash-command skill not named: $skill"
    }
    Assert-Match $doc 'linked but not startable' 'expected result of the check'
  }
  Assert-Match $readme '(?s)1\. \*\*Create the bot\*\*.*2\. \*\*Set the agent and model\*\*.*3\. \*\*Paste the prompt\.\*\*.*4\. \*\*Link its skill projects\*\*' 'four bot sub-steps'
}

Test-Case 'no doc says the hourly job keeps plugins on their latest versions, and both say how updates arrive' {
  foreach ($doc in @($readme, $guide)) {
    Assert-True (-not ($doc -match "keeps? them on the plugins' latest")) 'old update wording is still there'
    Assert-True (-not ($doc -match 'keep up with plugin updates')) 'old update wording is still there'
  }
  Assert-Match $readme 'only cop(y|ies) the version' 'README says what the hourly job does'
  Assert-Match $guide 'only cop(y|ies) the version' 'guide says what the hourly task does'
}

Test-Case 'both uninstall sections say to unlink and remove the skill projects first' {
  $r = $readme.Substring($readme.IndexOf('## Uninstalling'))
  $g = $guide.Substring($guide.IndexOf('## Uninstalling'))
  foreach ($doc in @($r, $g)) { Assert-Match $doc 'unlink.*remove (all five( projects)?|them) from Orca' 'unlink and remove first' }
}

Test-Case 'the CHANGELOG notes Windows support' {
  Assert-Match $changelog 'Windows support' 'entry'
}

Test-Case 'every bot folder is in the README and the guide, with its prompt and settings' {
  foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $repo 'bots') -Directory) {
    Assert-True (Test-Path -LiteralPath (Join-Path $dir.FullName 'SOUL.md')) "$($dir.Name) has no SOUL.md"
    Assert-True (Test-Path -LiteralPath (Join-Path $dir.FullName 'bot.yaml')) "$($dir.Name) has no bot.yaml"
    $name = (Get-Culture).TextInfo.ToTitleCase($dir.Name)
    Assert-True ($readme.Contains('`' + $name + '`')) "$name is not in the README bot steps"
    Assert-True ($guide.Contains('`' + $name + '`')) "$name is not in the Windows guide"
  }
}

Test-Case 'the Designer links its three skill folders and is not linked to the plugin skills' {
  $yaml = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') 'designer') 'bot.yaml'))
  foreach ($folder in @('demolab', 'modern-web-guidance', 'stitch-skills')) {
    Assert-True ($yaml.Contains("~/orca-skills/$folder")) "bot.yaml does not link $folder"
    Assert-True ($readme -match ('`Designer`[^\n]*`' + $folder + '`')) "README table does not link $folder to the Designer"
    Assert-True ($guide -match ('`Designer`[^\n]*`' + $folder + '`')) "guide table does not link $folder to the Designer"
  }
  Assert-True (-not ($yaml -match '(?m)^\s*-\s*~/orca-skills/(agent-skills|mattpocock-skills)')) 'the Designer must not link agent-skills or mattpocock-skills'
}

Test-Case 'the Designer prompt has the required steps' {
  $soul = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') 'designer') 'SOUL.md'))
  foreach ($needle in @('never write production code', 'DESIGN.md', 'Modern Web Guidance', 'guide IDs', 'Approve the design, or what should change?', 'Designer: design ready at <sha>', '@Coder implement spec #<issue> (size <S/M/L>)')) {
    Assert-True ($soul.Contains($needle)) "the Designer prompt lacks: $needle"
  }
}

Test-Case 'the prompts route UI specs through the Designer' {
  $soul = { param($n) [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') $n) 'SOUL.md')) }
  $planner = & $soul 'planner'; $coder = & $soul 'coder'; $reviewer = & $soul 'reviewer'
  foreach ($needle in @('Planner: forwarded to Designer', '@Designer design spec #<issue>', 'frontend: true', 'Forward to the Designer in independent or supervised mode (recommended: <default>), or leave it as a ticket?', 'Forward to the coder in independent or supervised mode (recommended: <default>), or leave it as a ticket?', 'Always ask this, every time')) {
    Assert-True ($planner.Contains($needle)) "the Planner prompt lacks: $needle"
  }
  foreach ($needle in @('Designer: design ready at <sha>', 'Modern Web Guidance', 'guide IDs', 'this is a resume')) {
    Assert-True ($coder.Contains($needle)) "the Coder prompt lacks: $needle"
  }
  foreach ($needle in @('guide IDs', 'Chrome DevTools', 'DESIGN.md', 'screenshots', 'only when the spec asks', 'Mode 1 only', 'Mode 2: there is no approved design')) {
    Assert-True ($reviewer.Contains($needle)) "the Reviewer prompt lacks: $needle"
  }
  foreach ($bot in @('coder', 'reviewer')) {
    $yaml = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') $bot) 'bot.yaml'))
    Assert-True ($yaml.Contains('~/orca-skills/modern-web-guidance')) "$bot does not link modern-web-guidance"
    Assert-True ($readme -match ('`' + (Get-Culture).TextInfo.ToTitleCase($bot) + '`[^\n]*`modern-web-guidance`')) "README table does not link modern-web-guidance to $bot"
    Assert-True ($guide -match ('`' + (Get-Culture).TextInfo.ToTitleCase($bot) + '`[^\n]*`modern-web-guidance`')) "guide table does not link modern-web-guidance to $bot"
  }
}

function Get-Soul([string]$bot) {
  return [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') $bot) 'SOUL.md'))
}

function Assert-Contains([string]$text, [string[]]$needles, [string]$label) {
  foreach ($needle in $needles) {
    Assert-True ($text.Contains($needle)) "$label lacks: $needle"
  }
}

Test-Case 'the Planner asks for the PR mode, records it and slices supervised specs' {
  Assert-Contains (Get-Soul 'planner') @(
    'Default PR mode: independent', 'no such line means supervised',
    'Planner: forwarded to Coder, mode <independent|supervised>',
    'Planner: forwarded to Designer, mode <independent|supervised>',
    'size S sub-tickets', '1/N, 2/N', 'its own goal and acceptance criteria',
    'before you hand off', "can't be built as written"
  ) 'the Planner prompt'
}

Test-Case 'the Coder opens, gates and merges the PR in independent mode' {
  Assert-Contains (Get-Soul 'coder') @(
    'Planner: forwarded to Coder, mode', '{{GITHUB_REVIEWER_IDENTITY}}', 'requested as reviewer',
    'Merge gate', 'every check is green', 'APPROVED review on the head commit', 'nits included', 'resolved',
    'one fix round', 'blocked', 'ready to merge', '--match-head-commit', 'Coder: merged'
  ) 'the Coder prompt'
}

Test-Case 'the Coder builds and opens a stack of slice PRs in supervised mode' {
  Assert-Contains (Get-Soul 'coder') @(
    'strictly in order', 'spec-<issue>-slice-<k>', 'Never merge', 're-slice', 'Slice <k> of <N>, based on #<PR>',
    'Closes #<sub-ticket>', 'change its base to main', 'into a branch whose PR is already merged', '@Planner'
  ) 'the Coder prompt'
}

Test-Case 'the Reviewer reviews on the PR in independent mode and per slice in supervised mode' {
  Assert-Contains (Get-Soul 'reviewer') @(
    'on GitHub for spec #<issue> (independent)', 'submit one GitHub review', 'approve, or request changes', 'inline comments',
    'after the fix round', 'review slice <k>/<N>', 'against its sub-ticket', 'one fix round per slice', '@Coder APPROVED slice <k>/<N>'
  ) 'the Reviewer prompt'
}

Test-Case 'the Reviewer marks its GitHub review with its own line and the commit' {
  Assert-Contains (Get-Soul 'reviewer') @('Reviewer verdict for commit <full commit sha>', 'first line') 'the Reviewer prompt'
}

Test-Case 'the Coder and the Reviewer use the same hand-off words' {
  $coder = Get-Soul 'coder'; $reviewer = Get-Soul 'reviewer'
  foreach ($text in @('on GitHub for spec #<issue> (independent)', 'review slice <k>/<N> on branch')) {
    Assert-True ($coder.Contains($text) -and $reviewer.Contains($text)) "the Coder and the Reviewer disagree on: $text"
  }
}

Test-Case 'the guides explain the design backend order and how to check Claude design' {
  $readme = [System.IO.File]::ReadAllText((Join-Path $repo 'README.md'))
  $config = [System.IO.File]::ReadAllText((Join-Path $repo 'config.example.env'))
  Assert-True ($config -match '(?m)^DESIGN_BACKENDS="stitch claude-design prototype"') 'the example config has no default DESIGN_BACKENDS'
  foreach ($text in @('DESIGN_BACKENDS', 'claude-design', 'Can you create a Claude design right now?')) {
    Assert-True ($readme.Contains($text)) "README lacks: $text"
  }
  foreach ($text in @('{{DESIGN_BACKEND_ORDER}}', '`stitch`, then `claude-design`, then `prototype`', '../README.md#the-designers-design-backends')) {
    Assert-True ($guide.Contains($text)) "Windows guide lacks: $text"
  }
  $designer = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repo 'bots') 'designer') 'SOUL.md'))
  foreach ($text in @('{{DESIGN_BACKEND_ORDER}}', 'claude-design.md', "the repo's CLAUDE.md names", 'always available, and the last fallback', 'why each earlier one')) {
    Assert-True ($designer.Contains($text)) "Designer prompt lacks: $text"
  }
}

function Get-DocSection([string]$text, [string]$start, [string]$end) {
  $from = $text.IndexOf($start)
  Assert-True ($from -ge 0) "no heading starting '$start'"
  $to = $text.IndexOf($end, $from + $start.Length)
  Assert-True ($to -gt $from) "no heading '$end' after '$start'"
  return $text.Substring($from, $to - $from)
}

Test-Case 'the Coder judges the Reviewer review and the Claude review separately' {
  $coder = Get-Soul 'coder'
  Assert-Contains $coder @('Reviewer verdict for commit <full commit sha>', 'judged separately', 'may already have started the Claude review', 'no Claude review') 'the Coder prompt'
  Assert-True ((Get-Soul 'reviewer').Contains('Reviewer verdict for commit <full commit sha>')) 'the Reviewer does not write the line the gate needs'
}

Test-Case 'the Coder ends its turn after a PR hand-off and asks again after every push' {
  Assert-Contains (Get-Soul 'coder') @('end your turn', 'After every push', '--squash', '--rebase') 'the Coder prompt'
}

Test-Case 'the Coder handles several repos and frontend slices' {
  Assert-Contains (Get-Soul 'coder') @("CLAUDE.md (several repos: the lead repo's)", 'only the last slice of the last repo also closes the spec') 'the Coder prompt'
  $slice = (Get-Soul 'coder') -split "`n" | Where-Object { $_.StartsWith('- One slice at a time') }
  Assert-Contains ([string]$slice) @('Modern Web Guidance guide IDs: <ids>') 'the slice hand-off'
}

Test-Case 'only the last repo closes the spec, and a spec that must stay open is never closed' {
  $coder = (Get-Soul 'coder') -split "`n"
  $open = $coder | Where-Object { $_.StartsWith('1. Run /pr to open the PR') }
  Assert-Contains ([string]$open) @(
    "closing this repo's tickets", 'Only the PR of the last repo also closes the spec', "an earlier repo's PR leaves it open"
  ) 'the independent PR step'
  Assert-Contains (Get-Soul 'coder') @('must stay open after the merge', 'no PR closes it, in either mode') 'the Coder prompt'
}

Test-Case 'the README and the architecture describe both PR modes, the merge gate, the stack and the default' {
  $arch = [System.IO.File]::ReadAllText((Join-Path $repo 'ARCHITECTURE.md'))
  foreach ($doc in @(@{ text = $readme; name = 'README' }, @{ text = $arch; name = 'ARCHITECTURE.md' })) {
    Assert-Contains $doc.text @('independent', 'supervised', 'merge gate', 'slice', 'stack', 'Default PR mode: independent') $doc.name
  }
  $flow = Get-DocSection $arch '## Flow' '## Where state lives'
  Assert-Contains $flow @('independent', 'supervised', 'merge gate', 'you review and merge') 'the ARCHITECTURE flow diagram'
  Assert-Contains $guide @('Default PR mode') 'the Windows guide'
}

Test-Case 'every skill folder in the bots settings and the config is in the setup and uninstall steps' {
  $names = @()
  foreach ($yaml in Get-ChildItem -LiteralPath (Join-Path $repo 'bots') -Recurse -Filter 'bot.yaml') {
    $names += [regex]::Matches([System.IO.File]::ReadAllText($yaml.FullName), '~/orca-skills/([\w-]+)') | ForEach-Object { $_.Groups[1].Value }
  }
  $config = [System.IO.File]::ReadAllText((Join-Path $repo 'config.example.env'))
  $names += [regex]::Matches($config, '(?m)^SKILL_PLUGINS="([^"]*)"') | ForEach-Object { $_.Groups[1].Value -split '\s+' | Where-Object { $_ } | ForEach-Object { ($_ -split '@')[0] } }
  $names += [regex]::Matches($config, '(?m)^SKILL_GIT_SOURCES="([^"]*)"') | ForEach-Object { $_.Groups[1].Value -split '\s+' | Where-Object { $_ } | ForEach-Object { ($_ -split '=')[0] } }
  $names = $names | Sort-Object -Unique
  Assert-True ($names.Count -ge 5) "found only $($names.Count) skill folders: $($names -join ', ')"
  $sections = @{
    'README setup step' = (Get-DocSection $readme '### 4. Add the skill folders' '### 5.')
    'README uninstall' = (Get-DocSection $readme '## Uninstalling' '## Troubleshooting')
    'Windows setup step' = (Get-DocSection $guide '## 7. Add the skill folders' '## 8.')
    'Windows uninstall' = (Get-DocSection $guide '## Uninstalling' '## First-user checklist')
  }
  foreach ($label in $sections.Keys) {
    foreach ($name in $names) {
      Assert-True ($sections[$label].Contains($name)) "$name is a skill folder in the settings but is missing from the $label"
    }
  }
}

Test-Case 'the bot tables in the README and the guide match the bots settings' {
  $all = @('mattpocock-skills', 'agent-skills', 'demolab', 'modern-web-guidance', 'stitch-skills')
  foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $repo 'bots') -Directory) {
    $yaml = [System.IO.File]::ReadAllText((Join-Path $dir.FullName 'bot.yaml'))
    $linked = @([regex]::Matches($yaml, '~/orca-skills/([\w-]+)') | ForEach-Object { $_.Groups[1].Value })
    $bot = $dir.Name.Substring(0, 1).ToUpper() + $dir.Name.Substring(1)
    $rows = @{
      'README' = ($readme -split "`n" | Where-Object { $_.StartsWith("| ``$bot`` | Claude Code |") })
      'Windows guide' = ($guide -split "`n" | Where-Object { $_.Trim().StartsWith("| ``$bot`` | ``") } | Select-Object -First 1)
    }
    foreach ($label in $rows.Keys) {
      $row = ([string]$rows[$label] -split '\*\*Not')[0]
      Assert-True ($row.Length -gt 0) "no row for $bot in the $label table"
      foreach ($name in $all) {
        if ($linked -contains $name) { Assert-True ($row.Contains($name)) "$bot links $name in bot.yaml but the $label row lacks it" }
        else { Assert-True (-not $row.Contains("``$name``")) "$bot does not link $name in bot.yaml but the $label row lists it" }
      }
    }
  }
}

Test-Case 'no doc still says two plugins, two projects or three bots' {
  foreach ($doc in @($readme, $guide, $trouble)) {
    Assert-True (-not ($doc -match '(?i)\bboth (plugins|projects)\b|\b(the|those|these) two (skill )?(plugins|projects)\b|\btwo Claude Code plugins\b')) 'a doc still says two/both plugins or projects'
    Assert-True (-not ($doc -match '(?i)three (working |claude code )?bots')) 'a doc still says three bots'
  }
}

Test-Case 'the README "How it works" covers all four bots, the design-ready hand-off and the same flow as ARCHITECTURE' {
  $how = Get-DocSection $readme '## How it works' '## Requirements'
  foreach ($bot in @('Planner', 'Designer', 'Coder', 'Reviewer')) {
    Assert-True ($how.Contains("**$bot**")) "How it works has no step for the $bot"
  }
  foreach ($text in @('design ready at <sha>', 'frontend: true', 'guide IDs', 'related to the change', '(#claude-on-github-optional)', '(#the-designers-design-backends)')) {
    Assert-True ($how.Contains($text)) "How it works lacks: $text"
  }
  Assert-True (-not $how.Contains('A fourth bot')) 'How it works still has the separate "fourth bot" paragraph'
  Assert-True ($how.IndexOf('**Designer**') -gt $how.IndexOf('**Planner**') -and $how.IndexOf('**Designer**') -lt $how.IndexOf('**Coder**')) 'the Designer step is not between the Planner and the Coder'
  Assert-True ($readme.Contains('## Claude on GitHub (optional)')) 'the Claude on GitHub section the line links to is gone'
  $arch = [System.IO.File]::ReadAllText((Join-Path $repo 'ARCHITECTURE.md'))
  foreach ($text in @('Designer: design ready at <sha>', 'related to the change')) {
    Assert-True ($arch.Contains($text)) "ARCHITECTURE.md lacks: $text"
  }
}

Complete-Tests
