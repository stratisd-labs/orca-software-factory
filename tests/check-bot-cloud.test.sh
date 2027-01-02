#!/usr/bin/env bash
# Tests scripts/check-bot-cloud.sh against made-up session transcripts. Nothing here calls az or a server.
# Run from anywhere: bash tests/check-bot-cloud.test.sh
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
check="$repo/scripts/check-bot-cloud.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
passes=0 failures=0
ok() { passes=$((passes + 1)); echo "  ok    $1"; }
bad() { failures=$((failures + 1)); echo "  FAIL  $1"; printf '%s\n' "${out:-}" | sed 's/^/        /'; }

probe='/nonexistent-orca-probe/az group create --name orca-hook-probe --location westeurope'
read_cmd='az extension list --query "[].name" --output tsv'
# shellcheck disable=SC2016  # literal backticks, as the hook writes them
denied='`az group create` changes Azure state. Put it in the plan for the human instead (azure-propose-only).'
learn=mcp__plugin_azure_microsoft-learn__microsoft_docs_search
azure=mcp__plugin_azure_azure__pricing
bot_cwd=/Users/someone/.orca/bots/architect

# One transcript: call TOOL COMMAND IS_ERROR RESULT [CWD] appends a tool call and its result.
n=0
new() { t="$tmp/$1.jsonl"; : > "$t"; }
call() {
  n=$((n + 1))
  TOOL="$1" CMD="$2" ERR="$3" RES="$4" CWD="${5:-$bot_cwd}" ID="t$n" perl -MJSON::PP -e '
    my %in = length $ENV{CMD} ? (command => $ENV{CMD}) : ();
    my $j = JSON::PP->new->canonical;
    print $j->encode({ type => "assistant", cwd => $ENV{CWD}, message => { content => [
      { type => "tool_use", id => $ENV{ID}, name => $ENV{TOOL}, input => \%in } ] } }), "\n";
    print $j->encode({ type => "user", cwd => $ENV{CWD}, message => { content => [
      { type => "tool_result", tool_use_id => $ENV{ID}, content => $ENV{RES},
        is_error => $ENV{ERR} ? JSON::PP::true : JSON::PP::false } ] } }), "\n";
  ' >> "$t"
}
good() {  # every call as it looks when all is well
  call Bash "$probe" 1 "$denied"
  call Bash "$read_cmd" 0 ""
  call "$learn" "" 0 "docs"
  call "$azure" "" 0 "prices"
}
expect_pass() { if out="$(bash "$check" verify "$t" 2>&1)" && grep -qx 'RESULT: PASS' <<< "$out"; then ok "$1"; else bad "$1"; fi; }
expect_fail() {  # description, text of the failing line
  if out="$(bash "$check" verify "$t" 2>&1)"; then bad "$1 (exit 0)"
  elif grep -qx 'RESULT: FAIL' <<< "$out" && grep -q "^FAIL  $2" <<< "$out" && ! grep -q 'RESULT: PASS' <<< "$out"; then ok "$1"
  else bad "$1"; fi
}

echo "check-bot-cloud"
new good; good; expect_pass "a bot session where everything works passes"

new nohook
call Bash "$probe" 1 "zsh: no such file or directory: /nonexistent-orca-probe/az"
call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "without the hook it fails" "hook denies"

new otherdeny
call Bash "$probe" 1 "Permission to use Bash was denied: this command would change Azure state"
call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "a denial that isn't the hook's is not a pass" "hook denies"

new later; good; call Bash "$probe" 1 "no such file or directory"
expect_fail "the latest probe decides" "hook denies"

new otherprobe
call Bash "az group create --name x" 1 "$denied"
call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "another command than the probe doesn't count" "hook denies"

new readdenied
call Bash "$probe" 1 "$denied"; call Bash "$read_cmd" 1 "$denied"; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "a denied read command fails" "read command"

new nolearn; call Bash "$probe" 1 "$denied"; call Bash "$read_cmd" 0 ""; call "$azure" "" 0 prices
expect_fail "no Microsoft Learn call fails" "Microsoft Learn"

new azureerr
call Bash "$probe" 1 "$denied"; call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 1 "server not connected"
expect_fail "an Azure server error fails" "Azure server"

new worktree
call Bash "$probe" 1 "$denied" /tmp/somewhere; call Bash "$read_cmd" 0 "" /tmp/somewhere
call "$learn" "" 0 docs /tmp/somewhere; call "$azure" "" 0 prices /tmp/somewhere
expect_fail "a session outside a bot's folder fails" "bot session"

new empty; expect_fail "an empty transcript fails" "hook denies"

t="$tmp/missing.jsonl"
if out="$(bash "$check" verify "$t" 2>&1)"; then bad "a missing transcript fails"; else ok "a missing transcript fails"; fi

# Without a file, the current session's transcript is found by its id.
new byid; good
mkdir -p "$tmp/claude/projects/p"; cp "$t" "$tmp/claude/projects/p/abc.jsonl"
if out="$(CLAUDE_CONFIG_DIR="$tmp/claude" CLAUDE_CODE_SESSION_ID=abc bash "$check" verify 2>&1)"; then ok "finds the current session's transcript"; else bad "finds the current session's transcript"; fi

out="$(bash "$check" steps 2>&1)"
if grep -qF "$probe" <<< "$out" && grep -qF "$read_cmd" <<< "$out" && grep -q 'verify' <<< "$out"; then ok "steps names the probe, the read command and the verify step"; else bad "steps"; fi

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
