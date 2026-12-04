# Static check that the Windows scripts only use what Windows PowerShell 5.1 has.
# The tests run on PowerShell 7, so this is how a 7-only feature gets caught here
# instead of on a Windows machine. It is a guard, not a proof: the first-user
# checklist in the Windows guide still runs the scripts on real 5.1.
. (Join-Path $PSScriptRoot 'helpers.ps1')

$repo = Split-Path -Parent $PSScriptRoot
$scripts = @(Get-ChildItem -LiteralPath (Join-Path $repo 'scripts') -Filter '*.ps1')

# Syntax that only exists in PowerShell 7 (AST node names).
$syntax7 = @(
  'TernaryExpressionAst', 'PipelineChainAst',
  'NullConditionalMemberAccessAst', 'NullConditionalIndexExpressionAst'
)
# Text patterns for 7-only operators, parameters and variables.
$text7 = @(
  @{ Pattern = '\?\?=?'; Why = 'null-coalescing operator' },
  @{ Pattern = '-AsHashtable'; Why = 'ConvertFrom-Json -AsHashtable' },
  @{ Pattern = '-Parallel'; Why = 'ForEach-Object -Parallel' },
  @{ Pattern = '-LeafBase'; Why = 'Split-Path -LeafBase' },
  @{ Pattern = '-AsByteStream'; Why = 'Get-Content -AsByteStream' },
  @{ Pattern = 'utf8NoBOM'; Why = '-Encoding utf8NoBOM' },
  @{ Pattern = '\$IsWindows|\$IsMacOS|\$IsLinux'; Why = '$IsWindows and friends' },
  @{ Pattern = '-AdditionalChildPath'; Why = 'Join-Path with more than two parts' },
  @{ Pattern = 'Get-Error\b'; Why = 'Get-Error' },
  @{ Pattern = 'ConvertTo-Json[^\r\n]*-EnumsAsStrings'; Why = 'ConvertTo-Json -EnumsAsStrings' }
)

Test-Case 'there are Windows scripts to check' {
  Assert-True ($scripts.Count -gt 0) 'no scripts/*.ps1 found'
}

foreach ($script in $scripts) {
  Test-Case "$($script.Name) declares Windows PowerShell 5.1 as the minimum" {
    $head = (Get-Content -LiteralPath $script.FullName -TotalCount 3) -join "`n"
    Assert-Match $head '#Requires -Version 5\.1' 'missing "#Requires -Version 5.1"'
  }

  Test-Case "$($script.Name) uses no PowerShell 7-only syntax" {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$tokens, [ref]$errors)
    Assert-Equal $errors.Count 0 "parse errors: $($errors | ForEach-Object { $_.Message })"
    $found = $ast.FindAll({ param($node) $syntax7 -contains $node.GetType().Name }, $true)
    Assert-Equal @($found).Count 0 "7-only syntax: $(@($found | ForEach-Object { $_.GetType().Name + ' at line ' + $_.Extent.StartLineNumber }) -join ', ')"
  }

  Test-Case "$($script.Name) uses no PowerShell 7-only operators or parameters" {
    # Comments and help text are skipped so they can mention these by name.
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$tokens, [ref]$errors)
    $code = ($tokens | Where-Object { $_.Kind -ne 'Comment' } | ForEach-Object { $_.Text }) -join ' '
    foreach ($rule in $text7) {
      Assert-True ($code -notmatch $rule.Pattern) "found $($rule.Why)"
    }
  }

  Test-Case "$($script.Name) has no byte order mark problems (saved without one or with one)" {
    $bytes = [System.IO.File]::ReadAllBytes($script.FullName)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $hasNonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
    # Windows PowerShell 5.1 reads a BOM-less file as the ANSI code page, which garbles non-ASCII text.
    Assert-True ($hasBom -or -not $hasNonAscii) 'file has non-ASCII characters but no byte order mark'
  }
}

Complete-Tests
