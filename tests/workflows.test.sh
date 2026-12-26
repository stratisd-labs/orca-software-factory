#!/usr/bin/env bash
# Checks the Claude workflows in .github/workflows: nothing .NET is left, every trigger that carries a
# person's text requires an owner, member or collaborator, fork PRs are refused, secrets appear only as
# named references, and nothing identifies a person or account. Run from anywhere: bash tests/workflows.test.sh
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
review="$repo/.github/workflows/claude-code-review.yml"
agent="$repo/.github/workflows/claude.yml"
passes=0 failures=0

expect() {  # description command...
  local what="$1"; shift
  if "$@" >/dev/null 2>&1; then passes=$((passes + 1)); echo "  ok    $what"
  else failures=$((failures + 1)); echo "  FAIL  $what"; fi
}
has() { grep -qE -- "$2" "$1"; }
lacks() { ! grep -qiE -- "$2" "$1"; }
count() { grep -cE -- "$2" "$1"; }

echo "workflows"
for f in "$review" "$agent"; do
  name="$(basename "$f")"
  expect "$name exists" test -f "$f"
  expect "$name has no .NET, NuGet, solution, lock-file, commit-lint or issue-form leftovers" \
    lacks "$f" 'dotnet|nuget|\.slnx?([^a-z]|$)|packages\.lock|lint-commit|ISSUE_TEMPLATE|\.agents/skills|AGENTS\.md|pandesmos'
  expect "$name guards on the CLAUDE_GITHUB_USER variable" has "$f" "vars\.CLAUDE_GITHUB_USER != ''"
  expect "$name has no email address, token or key written in it" \
    lacks "$f" '[A-Za-z0-9._-]+@[A-Za-z0-9-]+\.[a-z]{2,}|ghp_|github_pat_|sk-ant|ANTHROPIC_API_KEY=|gho_'
  expect "$name refers to secrets only by name" \
    test "$(grep -oE 'secrets\.[A-Za-z_]+' "$f" | sort -u | grep -vcE '^secrets\.(ANTHROPIC_API_KEY|CLAUDE_CODE_OAUTH_TOKEN|CLAUDE_GITHUB_PAT)$')" = 0
  expect "$name never prints a secret (no echo or printf of one)" \
    lacks "$f" '^[[:space:]]*(echo|printf)[[:space:]].*(\$\{\{[[:space:]]*secrets\.|\$\{?(ANTHROPIC|CLAUDE_CODE_OAUTH|CLAUDE_GITHUB_PAT))'
  expect "$name sets permissions for the job" has "$f" '^    permissions:'
  expect "$name sets no workflow-level write permission" lacks "$f" '^permissions:'
done

# Every trigger that carries text from a person must check who wrote it.
expect "the review workflow checks the commenter's association" \
  has "$review" 'github\.event\.comment\.author_association'
expect "the review workflow limits pull_request triggers to PRs from this repo" \
  has "$review" 'head\.repo\.full_name == github\.repository'
expect "the review workflow refuses fork PRs before the checkout" \
  test "$(grep -nE 'isCrossRepository|actions/checkout' "$review" | head -1 | grep -c isCrossRepository)" = 1
expect "the review workflow's checkout keeps no credentials" has "$review" 'persist-credentials: false'

expect "the agent checks the association of an issue comment" has "$agent" 'github\.event\.comment\.author_association'
expect "the agent checks the association of a review" has "$agent" 'github\.event\.review\.author_association'
expect "the agent checks the association of a new issue's author" has "$agent" 'github\.event\.issue\.author_association'
expect "the agent checks who wrote the triggering comment (issue and review comments) and review" \
  test "$(count "$agent" 'contains\(fromJSON\(.\["OWNER","MEMBER","COLLABORATOR"\].\), github\.event\.(comment|review)\.author_association\)')" = 3
expect "the agent requires a trusted issue author on the issue, comment, label and assignment paths" \
  test "$(count "$agent" 'contains\(fromJSON\(.\["OWNER","MEMBER","COLLABORATOR"\].\), github\.event\.issue\.author_association\)')" = 3
expect "the agent requires a trusted PR author on the review and review-comment paths" \
  test "$(count "$agent" 'contains\(fromJSON\(.\["OWNER","MEMBER","COLLABORATOR"\].\), github\.event\.pull_request\.author_association\)')" = 2
expect "the label path also requires a trusted issue author" \
  test "$(grep -A1 "label.name == 'claude'" "$agent" | grep -c 'issue\.author_association')" = 1
expect "the agent limits review events to PRs from this repo" \
  test "$(count "$agent" 'head\.repo\.full_name == github\.repository')" = 2
expect "the agent refuses a fork PR's comment before the checkout" \
  test "$(grep -nE 'isCrossRepository|actions/checkout' "$agent" | head -1 | grep -c isCrossRepository)" = 1
expect "the agent's only trigger without the variable is the claude label" \
  test "$(grep -c "github.event.label.name == 'claude'" "$agent")" = 1

# The agent runs only the factory's checks plus read-only git and gh commands.
allowed="$(grep -E -- '--allowedTools' "$agent")"
for cmd in 'shellcheck' 'bash tests/install.test.sh' 'bash tests/workflows.test.sh' 'bash tests/commitlint.test.sh' 'pwsh -NoProfile -File tests/run.ps1' 'zsh -n scripts/orca-skill-sync.sh' './scripts/render-souls.sh'; do
  expect "the agent may run: $cmd" grep -qF -- "Bash($cmd" <<< "$allowed"
done
expect "the agent has no write gh command (create, merge, edit, comment, close)" \
  lacks <(echo "$allowed") 'gh (pr|issue) (create|merge|edit|comment|close|review)|Bash\(gh pr \*\)|Bash\(gh issue \*\)|Bash\(git (push|commit)'
expect "the agent's prompt says to run the checks and never push red" has "$agent" 'Never push red'
expect "the allowed commands exist in the repo" \
  test -f "$repo/tests/install.test.sh" -a -f "$repo/tests/run.ps1" -a -f "$repo/scripts/render-souls.sh" -a -f "$repo/scripts/orca-skill-sync.sh"

# The review prompt loads the factory's rules.
for rule in README.md ARCHITECTURE.md commitlint.config.mjs 'bots/<bot>/SOUL.md' 'docs/windows-setup.md' 'blocking / suggestion / nit'; do
  expect "the review prompt mentions $rule" grep -qF -- "$rule" "$review"
done

# The release workflow: release-please with the org CI app's token, never the default token.
release="$repo/.github/workflows/release.yml"
echo
echo "release"
expect "release.yml exists" test -f "$release"
expect "it runs on push to main and by hand" has "$release" '^    branches: \[main\]'
expect "it can be started by hand" has "$release" 'workflow_dispatch:'
expect "the top-level permissions are read-only" test "$(sed -n '/^permissions:/,/^$/p' "$release" | grep -cE 'write')" = 0
expect "the top level sets contents: read" has "$release" '^  contents: read'
expect "it gets a token from the CI GitHub App" has "$release" 'actions/create-github-app-token@'
expect "the app token asks for contents and pull-requests write only" \
  test "$(grep -E 'permission-' "$release" | sed -E 's/^ *//' | sort | tr '\n' ' ')" = 'permission-contents: write permission-pull-requests: write '
expect "release-please uses the app token" has "$release" 'token: \$\{\{ steps\.app-token\.outputs\.token \}\}'
expect "the default GITHUB_TOKEN is never used" lacks "$release" 'GITHUB_TOKEN|secrets\.GITHUB'
expect "it never cancels a running release" has "$release" '^  cancel-in-progress: false'
expect "it names only the app's variable and secret" \
  test "$(grep -oE '(secrets|vars)\.[A-Za-z_]+' "$release" | sort -u | tr '\n' ' ')" = 'secrets.CI_APP_PRIVATE_KEY vars.CI_APP_CLIENT_ID '
expect "release-please reads the config and the manifest" has "$release" 'config-file: release-please-config.json'
# Every release PR raises the manifest, so the test checks the version's shape and that it agrees with the changelog.
manifest_version="$(sed -nE 's/.*"\.": "([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' "$repo/.release-please-manifest.json")"
changelog_version="$(sed -nE 's/^## \[([0-9]+\.[0-9]+\.[0-9]+)\].*/\1/p' "$repo/CHANGELOG.md" | head -1)"
version_at_least_1() { [[ "${1%%.*}" -ge 1 ]]; }
expect "the manifest holds one version, not lower than 1.0.0" version_at_least_1 "${manifest_version:-0}"
manifest_matches_changelog() { [[ -n "$manifest_version" && "$manifest_version" = "$changelog_version" ]]; }
expect "the manifest agrees with the newest changelog heading" manifest_matches_changelog
expect "tags keep the v<version> form" grep -q '"include-v-in-tag": true' "$repo/release-please-config.json"
expect "the package name is not added to the tag (v1.1.0, not orca-software-factory-v1.1.0)" \
  grep -q '"include-component-in-tag": false' "$repo/release-please-config.json"
expect "it is one package for the whole repo" test "$(grep -c '"release-type"' "$repo/release-please-config.json")" = 1
expect "chores, CI, tests and refactors are hidden from the changelog" \
  test "$(grep -c '"hidden": true' "$repo/release-please-config.json")" -ge 4
expect "features, fixes, performance and docs are shown" \
  test "$(grep -E '"type": "(feat|fix|perf|docs)"' "$repo/release-please-config.json" | grep -c hidden)" = 0
expect "the changelog has no hand-written Unreleased section" lacks "$repo/CHANGELOG.md" '^## \[Unreleased\]'
expect "the changelog keeps the 1.0.0 and 0.1.0 history" \
  test "$(grep -cE '^## \[(1\.0\.0|0\.1\.0)\]' "$repo/CHANGELOG.md")" = 2
expect "no doc tells contributors to write changelog entries by hand" \
  lacks <(cat "$repo/README.md" "$repo/docs/"*.md) 'note it in .CHANGELOG|add an entry|needs an entry'
expect "CI runs commitlint on pull requests" has "$repo/.github/workflows/ci.yml" 'commitlint'
ci="$repo/.github/workflows/ci.yml"
# job_if <name>: the `if:` line of one ci.yml job
job_if() { awk -v name="  $1:" '$0 == name {on=1; next} on && /^  [a-z_-]+:$/ {exit} on && /^    if:/ {print}' "$ci"; }
expect "a pull request starts CI when it is opened, pushed to, reopened or marked ready" \
  has "$ci" '^    types: \[opened, synchronize, reopened, ready_for_review\]'
for j in windows commitlint macos; do
  expect "the $j job is skipped while the pull request is a draft" \
    grep -qF 'github.event.pull_request.draft == false' <<<"$(job_if "$j")"
done
for j in windows macos; do
  expect "the $j job still runs on push" grep -qF "github.event_name != 'pull_request' ||" <<<"$(job_if "$j")"
done

if command -v actionlint >/dev/null 2>&1; then
  # actionlint's bundled data for actions/create-github-app-token@v3 predates its client-id input
  # (action.yml has it, with app-id now optional), so these two messages, for that action only, are ignored.
  expect "actionlint passes" actionlint \
    -ignore 'input "client-id" is not defined in action "actions/create-github-app-token@v3"' \
    -ignore 'missing input "app-id" which is required by action "actions/create-github-app-token@v3"' \
    "$review" "$agent" "$release" "$repo/.github/workflows/ci.yml"
else
  echo "  skip  actionlint is not installed"
fi

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
