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

# One transcript: call TOOL COMMAND IS_ERROR RESULT [CWD] appends a tool call and its result
# (IS_ERROR "none" records the call with no result). new starts one with the steps call.
n=0
new() { t="$tmp/$1.jsonl"; : > "$t"; steps_call; }
steps_call() { call Bash 'bash "/x/scripts/check-bot-cloud.sh" steps; echo "exit=$?"' 0 "Make these four tool calls"; }
call() {
  n=$((n + 1))
  TOOL="$1" CMD="$2" ERR="$3" RES="$4" CWD="${5:-$bot_cwd}" ID="t$n" perl -MJSON::PP -e '
    my %in = length $ENV{CMD} ? (command => $ENV{CMD}) : ();
    my $j = JSON::PP->new->canonical;
    print $j->encode({ type => "assistant", cwd => $ENV{CWD}, message => { content => [
      { type => "tool_use", id => $ENV{ID}, name => $ENV{TOOL}, input => \%in } ] } }), "\n";
    exit if $ENV{ERR} eq "none";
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

# An earlier run that passed must not count for a later one.
new spaced; good; steps_call
call Bash "$probe " 1 "no such file or directory"
call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "a later run's changed probe doesn't fall back to the earlier denial" "hook denies"

new unanswered; good; steps_call
call Bash "$probe" none ""
call Bash "$read_cmd" 0 ""; call "$learn" "" 0 docs; call "$azure" "" 0 prices
expect_fail "a later run's unanswered probe doesn't fall back to the earlier denial" "hook denies"

new noresult; good; call Bash "$probe" none ""
expect_fail "the newest probe with no result fails" "hook denies"

new stepsonly; good; steps_call
expect_fail "steps and then verify fails" "hook denies"

new nosteps; : > "$t"; good
expect_fail "calls without a steps call fail" "no steps call"

new othertool
call Bash "$probe" 1 "$denied"; call Bash "$read_cmd" 0 ""
call mcp__plugin_azure_microsoft-learn__microsoft_docs_fetch "" 0 page
call mcp__plugin_azure_azure__documentation "" 0 help
expect_fail "another Learn tool than the search doesn't count" "Microsoft Learn"
expect_fail "another Azure tool than pricing doesn't count" "Azure server"

new empty; : > "$t"; expect_fail "an empty transcript fails" "no steps call"

t="$tmp/missing.jsonl"
if out="$(bash "$check" verify "$t" 2>&1)"; then bad "a missing transcript fails"
elif [[ "$(tail -n 1 <<< "$out")" == "RESULT: FAIL" ]] && grep -q 'verify <transcript' <<< "$out"; then ok "a missing transcript fails and says what to do"
else bad "a missing transcript fails and says what to do"; fi

# Without a file, the current session's transcript is found by its id.
new byid; good
mkdir -p "$tmp/claude/projects/p"; cp "$t" "$tmp/claude/projects/p/abc.jsonl"
if out="$(CLAUDE_CONFIG_DIR="$tmp/claude" CLAUDE_CODE_SESSION_ID=abc bash "$check" verify 2>&1)"; then ok "finds the current session's transcript"; else bad "finds the current session's transcript"; fi

new installed; : > "$t"
call Bash 'bash "/Users/some one/bin/check-bot-cloud.sh" steps' 0 "Make these four tool calls"; good
expect_pass "a steps call to the installed copy counts"

out="$(bash "$check" steps 2>&1)"
if grep -qF "$probe" <<< "$out" && grep -qF "$read_cmd" <<< "$out" && grep -q 'verify' <<< "$out"; then ok "steps names the probe, the read command and the verify step"; else bad "steps"; fi

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
