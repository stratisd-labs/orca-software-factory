# Tests for scripts/orca-skill-sync.ps1, run against a fake plugin cache.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$sync = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts') 'orca-skill-sync.ps1'

# A fake cache: <root>/<marketplace>/<plugin>/<version>/skills/<name>/SKILL.md
function New-FakeCache([string]$Root, [string]$Marketplace, [string]$Plugin, [hashtable]$Versions) {
  foreach ($version in $Versions.Keys) {
    foreach ($relative in $Versions[$version]) {
      New-File (Join-Path (Join-Path (Join-Path (Join-Path $Root $Marketplace) $Plugin) $version) $relative) "skill from $version at $relative"
    }
  }
}

function Invoke-Sync($Work, [string[]]$Extra = @()) {
  $args1 = @('-Plugin', 'demo', '-Marketplace', 'market', '-Dest', (Join-Path $Work 'dest'), '-CacheRoot', (Join-Path $Work 'cache')) + $Extra
  return Invoke-Script $sync $args1
}

function Get-Skills($Work) {
  $dir = Join-Path (Join-Path (Join-Path $Work 'dest') '.claude') 'skills'
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  return @(Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name | ForEach-Object { $_.Name })
}

Test-Case 'picks the newest version numerically (1.10.0 beats 1.9.0)' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{
    '1.9.0' = @('skills/old-one/SKILL.md')
    '1.10.0' = @('skills/new-one/SKILL.md')
    '1.2.0' = @('skills/older/SKILL.md')
  }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'new-one' 'mirrored skills'
  Assert-Equal ([System.IO.File]::ReadAllText((Join-Path (Join-Path $w 'dest') '.plugin-version'))) "1.10.0`n" 'plugin version file'
  Assert-Match $r.Out 'orca-skill-sync: 1 skills from demo 1.10.0 ->' 'summary line'
}

Test-Case 'finds skills at any depth and flattens each into its own folder' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{
    '2.0.0' = @(
      'skills/top/SKILL.md', 'skills/top/notes.md',
      'skills/group/inner/SKILL.md', 'skills/group/inner/refs/a.md',
      'a/b/c/d/deep/SKILL.md')
  }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'deep,inner,top' 'mirrored skills'
  $dest = Join-Path (Join-Path (Join-Path $w 'dest') '.claude') 'skills'
  Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $dest 'top') 'notes.md')) 'sibling files are copied with the skill'
  Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $dest 'inner') 'refs') 'a.md')) 'nested folders are copied with the skill'
  Assert-Match $r.Out '3 skills' 'count'
}

Test-Case 'on a duplicate name keeps the first and warns' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{
    '1.0.0' = @('a-first/dup/SKILL.md', 'b-second/dup/SKILL.md', 'c/other/SKILL.md')
  }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'dup,other' 'mirrored skills'
  $kept = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $w 'dest') '.claude') 'skills') 'dup') 'SKILL.md'))
  Assert-Match $kept 'a-first' 'the first duplicate is the one kept'
  Assert-Match ($r.Out + $r.Err) "duplicate skill name 'dup', keeping the first" 'warning'
  Assert-Match $r.Out '2 skills' 'count excludes the skipped duplicate'
}

Test-Case 'replaces the old mirror: skills removed upstream disappear' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('s/keep/SKILL.md', 's/gone/SKILL.md') }
  [void](Invoke-Sync $w)
  Remove-Item -LiteralPath (Join-Path (Join-Path (Join-Path (Join-Path $w 'cache') 'market') 'demo') '1.0.0') -Recurse -Force
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.1.0' = @('s/keep/SKILL.md') }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'keep' 'mirrored skills'
}

Test-Case 'a failed run leaves the old mirror in place and no temp folder behind' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('s/keep/SKILL.md') }
  [void](Invoke-Sync $w)
  # A newer version whose skill can't be read, so copying it fails half way.
  $newer = Join-Path (Join-Path (Join-Path (Join-Path $w 'cache') 'market') 'demo') '2.0.0'
  New-File (Join-Path $newer 's/new/SKILL.md')
  $skillDir = Join-Path (Join-Path $newer 's') 'new'
  $lock = $null
  if (Test-OnWindows) {
    # Hold the file open with no sharing: a copy of it fails.
    $lock = New-Object System.IO.FileStream((Join-Path $skillDir 'SKILL.md'), 'Open', 'Read', 'None')
  } else {
    & chmod 000 $skillDir
  }
  try {
    $r = Invoke-Sync $w
    Assert-True ($r.ExitCode -ne 0) 'expected a non-zero exit code'
    Assert-Equal ((Get-Skills $w) -join ',') 'keep' 'the old mirror is still there'
    $skillsParent = Join-Path (Join-Path $w 'dest') '.claude'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $skillsParent 'skills.tmp'))) 'temp folder was cleaned up'
  } finally {
    if ($lock) { $lock.Dispose() } else { & chmod 755 $skillDir }
  }
}

Test-Case 'writes the plugin version file and makes the destination a git repo' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '3.4.5' = @('s/one/SKILL.md') }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  $dest = Join-Path $w 'dest'
  Assert-True (Test-Path -LiteralPath (Join-Path $dest '.git')) 'destination is a git repo'
  $bytes = [System.IO.File]::ReadAllBytes((Join-Path $dest '.plugin-version'))
  Assert-True (-not ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF)) 'version file has no byte order mark'
  Assert-Equal ([System.Text.Encoding]::ASCII.GetString($bytes)) "3.4.5`n" 'version file content'
}

Test-Case 'leaves an existing git repo alone' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('s/one/SKILL.md') }
  $dest = Join-Path $w 'dest'
  New-Item -ItemType Directory -Path $dest | Out-Null
  & git -C $dest init -q
  & git -C $dest config user.email t@example.com
  & git -C $dest config user.name t
  New-File (Join-Path $dest 'keep.txt')
  & git -C $dest add keep.txt
  & git -C $dest commit -q -m first
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((& git -C $dest log --oneline | Measure-Object).Count) 1 'history is untouched'
}

Test-Case 'with no installed versions it exits non-zero with a clear message' {
  $w = New-TestDir
  $r = Invoke-Sync $w
  Assert-True ($r.ExitCode -ne 0) 'expected a non-zero exit code'
  Assert-Match $r.Err 'orca-skill-sync: no installed versions under .*demo' 'message names the cache folder'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $w 'dest'))) 'nothing is created'
}

Test-Case 'an empty plugin folder counts as no installed versions' {
  $w = New-TestDir
  New-Item -ItemType Directory -Path (Join-Path (Join-Path (Join-Path (Join-Path $w 'cache') 'market') 'demo') '') -Force | Out-Null
  $r = Invoke-Sync $w
  Assert-True ($r.ExitCode -ne 0) 'expected a non-zero exit code'
}

Test-Case 're-running gives the same result' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('s/a/SKILL.md', 's/b/SKILL.md', 's/b/extra/x.md') }
  $first = Invoke-Sync $w
  $dest = Join-Path $w 'dest'
  function Get-Snapshot {
    (Get-ChildItem -LiteralPath $dest -Recurse -File -Force |
      Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
      Sort-Object FullName |
      ForEach-Object { $_.FullName.Substring($dest.Length) + ':' + [System.IO.File]::ReadAllText($_.FullName) }) -join '|'
  }
  $before = Get-Snapshot
  $second = Invoke-Sync $w
  Assert-Equal $second.ExitCode 0 "second exit code (stderr: $($second.Err))"
  Assert-Equal (Get-Snapshot) $before 'files after the second run'
  Assert-Equal $second.Out $first.Out 'output'
}

Test-Case 'defaults come from the same environment variables as the macOS script' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('s/one/SKILL.md') }
  $r = Invoke-Script $sync @('-CacheRoot', (Join-Path $w 'cache')) @{
    PLUGIN = 'demo'; MARKETPLACE = 'market'; DEST = (Join-Path $w 'from-env')
  }
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path (Join-Path $w 'from-env') '.claude') 'skills') 'one')) 'mirrored into DEST from the environment'
}

Test-Case 'default destination and cache sit under the home folder' {
  $text = [System.IO.File]::ReadAllText($sync)
  Assert-Match $text "Join-Path \(Join-Path \`$HOME 'orca-skills'\) \`$Plugin" 'default destination is ~\orca-skills\<plugin>'
  Assert-Match $text "Join-Path \(Join-Path \(Join-Path \`$HOME '\.claude'\) 'plugins'\) 'cache'" 'default cache is ~\.claude\plugins\cache'
  Assert-Match $text "'mattpocock-skills'" 'default plugin'
  Assert-Match $text "'claude-plugins-official'" 'default marketplace'
}

# A local git repository to use as -GitSource (a file:// URL, so a shallow clone works offline).
function New-SourceRepo([string]$Work, [hashtable]$Files) {
  $repo = Join-Path $Work 'source'
  New-Item -ItemType Directory -Path $repo -Force | Out-Null
  & git -C $repo init -q
  Add-SourceCommit $repo $Files 'first'
  return $repo
}

function Add-SourceCommit([string]$Repo, [hashtable]$Files, [string]$Message) {
  foreach ($relative in $Files.Keys) {
    if ($null -eq $Files[$relative]) {
      Remove-Item -LiteralPath (Join-Path $Repo $relative) -Recurse -Force
    } else {
      New-File (Join-Path $Repo $relative) $Files[$relative]
    }
  }
  & git -C $Repo add -A
  & git -C $Repo -c user.name=test -c user.email=test@example.com commit -q -m $Message
}

function Get-Sha([string]$Repo) { return ((& git -C $Repo rev-parse --short HEAD) | Out-String).Trim() }

function Invoke-GitSync($Work, [string]$Url) {
  return Invoke-Script $sync @('-Plugin', 'stitch', '-Dest', (Join-Path $Work 'dest'), '-GitSource', $Url, '-GitCache', (Join-Path $Work 'gitcache'))
}

Test-Case 'a git source is cloned and its skills mirrored, with the commit as the version' {
  $w = New-TestDir
  $repo = New-SourceRepo $w @{
    'plugins/stitch-design/skills/design-md/SKILL.md' = 'design'
    'plugins/stitch-design/skills/extract/SKILL.md' = 'extract'
    '.agents/skills/hidden/SKILL.md' = 'must not be mirrored'
  }
  $r = Invoke-GitSync $w ([System.Uri]::new($repo).AbsoluteUri)
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'design-md,extract' 'mirrored skills (hidden folder skipped)'
  $sha = Get-Sha $repo
  Assert-Equal ([System.IO.File]::ReadAllText((Join-Path (Join-Path $w 'dest') '.plugin-version'))) "$sha`n" 'version file holds the commit'
  Assert-Match $r.Out "orca-skill-sync: 2 skills from stitch $sha ->" 'summary line'
}

Test-Case 'a git source is updated on the next run: new commit, new skill, removed skill gone' {
  $w = New-TestDir
  $repo = New-SourceRepo $w @{ 'plugins/p/skills/old/SKILL.md' = 'old'; 'plugins/p/skills/keep/SKILL.md' = 'keep' }
  $url = [System.Uri]::new($repo).AbsoluteUri
  [void](Invoke-GitSync $w $url)
  Add-SourceCommit $repo @{ 'plugins/p/skills/old' = $null; 'plugins/p/skills/added/SKILL.md' = 'added' } 'second'
  $r = Invoke-GitSync $w $url
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'added,keep' 'mirrored skills after the update'
  Assert-Equal ([System.IO.File]::ReadAllText((Join-Path (Join-Path $w 'dest') '.plugin-version'))) ((Get-Sha $repo) + "`n") 'version is the new commit'
}

Test-Case 'a failed update keeps the old mirror and exits 0 with a warning' {
  $w = New-TestDir
  $repo = New-SourceRepo $w @{ 'plugins/p/skills/one/SKILL.md' = 'one' }
  $url = [System.Uri]::new($repo).AbsoluteUri
  [void](Invoke-GitSync $w $url)
  Remove-Item -LiteralPath $repo -Recurse -Force
  $r = Invoke-GitSync $w $url
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'one' 'the old mirror is still there'
  # Windows PowerShell 5.1 wraps long warning lines, so compare the text with whitespace collapsed.
  $text = ($r.Out + ' ' + $r.Err) -replace '\s+', ' '
  Assert-Match $text 'could not update \S+; keeping what is already downloaded' 'warning'
}

Test-Case 'a first download that fails exits non-zero, says so and leaves nothing behind' {
  $w = New-TestDir
  $r = Invoke-GitSync $w ([System.Uri]::new((Join-Path $w 'no-such-repo')).AbsoluteUri)
  Assert-True ($r.ExitCode -ne 0) 'expected a non-zero exit code'
  Assert-Match $r.Err 'orca-skill-sync: could not download ' 'message'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path (Join-Path $w 'gitcache') 'stitch'))) 'no half clone left behind'
  Assert-Equal (Get-Skills $w).Count 0 'nothing mirrored'
}

Test-Case 'plugin skills inside a dot folder are skipped, like on macOS' {
  $w = New-TestDir
  New-FakeCache (Join-Path $w 'cache') 'market' 'demo' @{ '1.0.0' = @('skills/real/SKILL.md', '.hidden/skills/ghost/SKILL.md') }
  $r = Invoke-Sync $w
  Assert-Equal $r.ExitCode 0 "exit code (stderr: $($r.Err))"
  Assert-Equal ((Get-Skills $w) -join ',') 'real' 'mirrored skills'
}

Complete-Tests
