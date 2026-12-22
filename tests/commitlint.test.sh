#!/usr/bin/env bash
# Checks the commit rule: commitlint.config.mjs accepts conventional messages and fails any other, naming it.
# Needs Node.js (it runs commitlint through npx). Run from anywhere: bash tests/commitlint.test.sh
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
passes=0 failures=0
expect() {  # description command...
  local what="$1"; shift
  if "$@" >/dev/null 2>&1; then passes=$((passes + 1)); echo "  ok    $what"
  else failures=$((failures + 1)); echo "  FAIL  $what"; fi
}
lint() { printf '%s\n' "$1" | (cd "$repo" && npx --yes -p @commitlint/cli@21 -p @commitlint/config-conventional@21 commitlint --config commitlint.config.mjs 2>&1); }
passes_lint() { lint "$1" >/dev/null; }
fails_lint() { ! lint "$1" >/dev/null; }

echo "commitlint"
if ! command -v npx >/dev/null 2>&1; then echo "  skip  npx is not installed"; exit 0; fi
expect "the config exists" test -f "$repo/commitlint.config.mjs"
for ok in 'feat: move the bots to the 5.6 models' 'fix(coder): write conventional commits where the repo asks' 'docs: explain the release flow' 'feat!: rename the config file' 'ci(release): run release-please'; do
  expect "accepts: $ok" passes_lint "$ok"
done
for bad in 'Move the bots to the 5.6 models' 'Updated the readme' 'wip' 'fix the coder prompt'; do
  expect "fails: $bad" fails_lint "$bad"
done
expect "a failure names the offending message" grep -qF 'Move the bots' <<< "$(lint 'Move the bots to the 5.6 models')"
expect "a merge commit is ignored" passes_lint 'Merge pull request #55 from stratisd-labs/spec-orca-software-factory-53'
expect "a breaking change footer is accepted" passes_lint $'feat: drop the old config\n\nBREAKING CHANGE: config.env is renamed'

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
