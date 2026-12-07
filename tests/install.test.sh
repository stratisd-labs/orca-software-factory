#!/usr/bin/env bash
# Tests for scripts/install.sh with a stubbed `claude` and `launchctl` and a temporary home
# folder, so nothing real is installed or loaded. Run: bash tests/install.test.sh (macOS).

set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
passes=0
failures=0

pass() { passes=$((passes + 1)); echo "  ok    $1"; }
fail() { failures=$((failures + 1)); echo "  FAIL  $1"; echo "        $2"; }

# expect <name> <detail> <command...>: passes when the command succeeds.
expect() {
  local name="$1" detail="$2"
  shift 2
  if "$@"; then pass "$name"; else fail "$name" "$detail"; fi
}

# Helpers for expect.
out_has() { grep -q -- "$1" <<< "$OUT"; }
not_out_has() { ! out_has "$1"; }
call_has() { grep -qxF -- "$1" "$T/calls"; }
call_lacks() { ! grep -qF -- "$1" "$T/calls"; }
is_empty_file() { [[ ! -s "$1" ]]; }
exists() { [[ -e "$1" ]]; }
absent() { [[ ! -e "$1" ]]; }
rc_is_zero() { [[ "$RC" == 0 ]]; }
rc_not_zero() { [[ "$RC" != 0 ]]; }

# A fresh sandbox: a copy of the scripts, a config, a temporary HOME and stub commands.
#   claude plugin marketplace add <repo>   logs; fails if STUB_FAIL_MARKETPLACE is set
#   claude plugin install <p@m> --scope s  logs; fails if STUB_FAIL_INSTALL names <p@m>;
#                                          otherwise fills the plugin cache like the real one
#   launchctl                              does nothing
new_sandbox() {
  T="$(mktemp -d)"
  mkdir -p "$T/repo" "$T/home" "$T/stub"
  cp -R "$repo/scripts" "$T/repo/scripts"
  cp "$repo/config.example.env" "$T/repo/config.env"
  : > "$T/calls"
  : > "$T/env"
  cat > "$T/stub/claude" <<'STUB'
#!/bin/sh
echo "claude $*" >> "$STUB_LOG"
echo "env CLAUDE_CONFIG_DIR=${CLAUDE_CONFIG_DIR-unset} GIT_CONFIG_COUNT=${GIT_CONFIG_COUNT-unset} $GIT_CONFIG_KEY_0=$GIT_CONFIG_VALUE_0 $GIT_CONFIG_KEY_1=$GIT_CONFIG_VALUE_1" >> "$STUB_ENV_LOG"
if [ "$1 $2" = "plugin marketplace" ]; then
  [ -n "$STUB_FAIL_MARKETPLACE" ] && exit 1
  exit 0
fi
if [ "$1 $2" = "plugin update" ]; then
  if [ -t 0 ]; then echo "stdin=tty" >> "$STUB_ENV_LOG"; else echo "stdin=notty" >> "$STUB_ENV_LOG"; fi
  [ "$3" = "$STUB_FAIL_UPDATE" ] && exit 1
  plugin="${3%@*}"; market="${3#*@}"
  case "$STUB_NEW_VERSION" in
    "$plugin="*)
      v="${STUB_NEW_VERSION#*=}"
      mkdir -p "$HOME/.claude/plugins/cache/$market/$plugin/$v/skills/newskill"
      echo "skill from $v" > "$HOME/.claude/plugins/cache/$market/$plugin/$v/skills/newskill/SKILL.md" ;;
  esac
  exit 0
fi
if [ "$1 $2" = "plugin install" ]; then
  [ "$3" = "$STUB_FAIL_INSTALL" ] && exit 1
  plugin="${3%@*}"; market="${3#*@}"
  mkdir -p "$HOME/.claude/plugins/cache/$market/$plugin/1.0.0"
  exit 0
fi
exit 0
STUB
  printf '#!/bin/sh\nexit 0\n' > "$T/stub/launchctl"
  chmod +x "$T/stub/claude" "$T/stub/launchctl"
}

# run_install: runs the sandboxed install.sh; sets OUT and RC.
run_install() {
  # The ambient CLAUDE_CONFIG_DIR (an Orca terminal sets one) must not leak in; a test sets CCD to simulate it.
  OUT="$(env -u CLAUDE_CONFIG_DIR ${CCD:+CLAUDE_CONFIG_DIR="$CCD"} \
    HOME="$T/home" PATH="$T/stub:$PATH" STUB_LOG="$T/calls" STUB_ENV_LOG="$T/env" \
    STUB_FAIL_INSTALL="${STUB_FAIL_INSTALL:-}" STUB_FAIL_MARKETPLACE="${STUB_FAIL_MARKETPLACE:-}" \
    STUB_FAIL_UPDATE="${STUB_FAIL_UPDATE:-}" STUB_NEW_VERSION="${STUB_NEW_VERSION:-}" \
    "$T/repo/scripts/install.sh" 2>&1)"
  RC=$?
}

cache() { mkdir -p "$T/home/.claude/plugins/cache/$1/$2/1.0.0"; }
calls() { cat "$T/calls"; }
env_calls() { cat "$T/env"; }
env_lines() { grep -c '^env ' "$T/env"; }

echo "install.sh"

# 1. A missing plugin is installed, at user scope, after adding its marketplace.
new_sandbox
cache claude-plugins-official mattpocock-skills
run_install
expect "exits 0 when a plugin is missing and gets installed" "exit $RC: $OUT" rc_is_zero
expect "adds the configured marketplace for the missing plugin" "calls: $(calls)" \
  call_has 'claude plugin marketplace add addyosmani/agent-skills'
expect "installs the missing plugin at user scope" "calls: $(calls)" \
  call_has 'claude plugin install agent-skills@addy-agent-skills --scope user'
expect "does not reinstall the plugin that is already installed" "calls: $(calls)" call_lacks 'plugin install mattpocock-skills'
expect "installs the scripts and goes on to the sync jobs" "out: $OUT" exists "$T/home/bin/orca-skill-sync.sh"
rm -rf "$T"

# 2. Nothing missing: no claude plugin calls at all.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
run_install
expect "exits 0 when nothing is missing" "exit $RC: $OUT" rc_is_zero
expect "installs nothing and adds no marketplace when nothing is missing" "calls: $(calls)" call_lacks 'plugin install'
expect "adds no marketplace when nothing is missing" "calls: $(calls)" call_lacks 'marketplace add'
rm -rf "$T"

# 3. A plugin from a built-in marketplace needs no marketplace add.
new_sandbox
cache addy-agent-skills agent-skills
run_install
expect "installs a built-in marketplace's plugin" "calls: $(calls)" \
  call_has 'claude plugin install mattpocock-skills@claude-plugins-official --scope user'
expect "adds no marketplace for it" "calls: $(calls)" call_lacks 'marketplace add'
rm -rf "$T"

# 4. An install failure exits non-zero and names the plugin and the command.
new_sandbox
cache claude-plugins-official mattpocock-skills
STUB_FAIL_INSTALL="agent-skills@addy-agent-skills" run_install
expect "exits non-zero when an install fails" "exit $RC: $OUT" rc_not_zero
expect "names the plugin and the failed command" "out: $OUT" \
  out_has "could not install plugin agent-skills: 'claude plugin install agent-skills@addy-agent-skills --scope user' failed"
expect "starts no sync job after a failed install" "out: $OUT" absent "$T/home/Library/LaunchAgents"
rm -rf "$T"

# 4b. A failing plugin from a marketplace that isn't in SKILL_MARKETPLACES gets a hint to add it.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
sed -i.bak 's/^SKILL_PLUGINS="/SKILL_PLUGINS="newplug@unlisted-market /' "$T/repo/config.env"
STUB_FAIL_INSTALL="newplug@unlisted-market" run_install
expect "exits non-zero for a failing plugin from an unlisted marketplace" "exit $RC: $OUT" rc_not_zero
expect "tells the user to add the marketplace to SKILL_MARKETPLACES" "out: $OUT" \
  out_has "add it to SKILL_MARKETPLACES in config.env as unlisted-market=owner/repo"
rm -rf "$T"

# 4c. A failing plugin from a listed marketplace gets no such hint.
new_sandbox
cache claude-plugins-official mattpocock-skills
STUB_FAIL_INSTALL="agent-skills@addy-agent-skills" run_install
expect "gives no marketplace hint when the marketplace is listed" "out: $OUT" not_out_has "add it to SKILL_MARKETPLACES"
rm -rf "$T"

# 4d. CLAUDE_CONFIG_DIR is removed for the claude commands, and one line says so.
new_sandbox
cache claude-plugins-official mattpocock-skills
CCD="/some/orca/profile" run_install
expect "exits 0 with CLAUDE_CONFIG_DIR set" "exit $RC: $OUT" rc_is_zero
expect "prints a line saying CLAUDE_CONFIG_DIR was ignored and plugins go to ~/.claude" "out: $OUT" \
  out_has "CLAUDE_CONFIG_DIR is set (/some/orca/profile); ignoring it: plugins are installed in ~/.claude"
expect "prints that line once" "out: $OUT" test "$(grep -c 'CLAUDE_CONFIG_DIR is set' <<< "$OUT")" = 1
expect "the claude commands do not see CLAUDE_CONFIG_DIR" "env: $(env_calls)" test -n "$(env_calls)" -a "$(grep -c 'CLAUDE_CONFIG_DIR=unset' "$T/env")" = "$(env_lines)"
rm -rf "$T"

# 4e. Without CLAUDE_CONFIG_DIR nothing extra is printed.
new_sandbox
cache claude-plugins-official mattpocock-skills
run_install
expect "prints nothing about CLAUDE_CONFIG_DIR when it is not set" "out: $OUT" not_out_has "CLAUDE_CONFIG_DIR"
rm -rf "$T"

# 4f. Every claude plugin call gets the GitHub SSH-to-HTTPS rewrite, and global Git config stays untouched.
new_sandbox
run_install
expect "there were claude calls to check" "calls: $(calls)" test "$(env_lines)" -ge 3
expect "every claude call sees the https rewrite for git@github.com:" "env: $(env_calls)" \
  test "$(grep -c 'GIT_CONFIG_COUNT=2 url.https://github.com/.insteadOf=git@github.com: url.https://github.com/.insteadOf=ssh://git@github.com/' "$T/env")" = "$(env_lines)"
expect "no global Git config was written" "home: $(ls -A "$T/home")" absent "$T/home/.gitconfig"
expect "no XDG Git config was written" "home: $(ls -A "$T/home")" absent "$T/home/.config/git"
rm -rf "$T"

# 8. Updates: a new version is installed, mirrored in the same run and reported; the other is up to date.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
STUB_NEW_VERSION="agent-skills=2.0.0" run_install
expect "exits 0 on a run that updates a plugin" "exit $RC: $OUT" rc_is_zero
expect "updates every installed plugin at user scope" "calls: $(calls)" call_has 'claude plugin update mattpocock-skills@claude-plugins-official --scope user'
expect "updates the second plugin at user scope" "calls: $(calls)" call_has 'claude plugin update agent-skills@addy-agent-skills --scope user'
expect "refreshes each marketplace first" "calls: $(calls)" call_has 'claude plugin marketplace update addy-agent-skills'
expect "refreshes the other marketplace too" "calls: $(calls)" call_has 'claude plugin marketplace update claude-plugins-official'
expect "reports the update from X to Y" "out: $OUT" out_has "updated agent-skills@addy-agent-skills from 1.0.0 to 2.0.0"
expect "reports the plugin that was already up to date" "out: $OUT" out_has "already up to date: mattpocock-skills@claude-plugins-official (1.0.0)"
expect "never passes -y or --yes" "calls: $(calls)" call_lacks ' -y'
expect "never passes --yes either" "calls: $(calls)" call_lacks '--yes'
expect "closes stdin so a confirmation can't be answered" "env: $(env_calls)" test "$(grep -c 'stdin=tty' "$T/env")" = 0
expect "mirrors the new version in the same run (version file)" "out: $OUT" \
  test "$(cat "$T/home/orca-skills/agent-skills/.plugin-version")" = "2.0.0"
expect "mirrors the new version in the same run (skills)" "out: $OUT" exists "$T/home/orca-skills/agent-skills/.claude/skills/newskill/SKILL.md"
rm -rf "$T"

# 9. A failed update warns, keeps the old version and still exits 0.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
STUB_FAIL_UPDATE="agent-skills@addy-agent-skills" STUB_NEW_VERSION="agent-skills=2.0.0" run_install
expect "exits 0 when an update fails" "exit $RC: $OUT" rc_is_zero
expect "warns that the update failed and which version was kept" "out: $OUT" \
  out_has "warning: update failed for agent-skills@addy-agent-skills (kept 1.0.0)"
expect "still updates the other plugin" "calls: $(calls)" call_has 'claude plugin update mattpocock-skills@claude-plugins-official --scope user'
expect "keeps mirroring the version it has" "out: $OUT" test "$(cat "$T/home/orca-skills/agent-skills/.plugin-version")" = "1.0.0"
rm -rf "$T"

# 10. A failed marketplace refresh is a warning too.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
STUB_FAIL_MARKETPLACE=1 run_install
expect "exits 0 when a marketplace refresh fails" "exit $RC: $OUT" rc_is_zero
expect "warns about the marketplace" "out: $OUT" out_has "warning: could not refresh marketplace"
rm -rf "$T"

# 11. Sync jobs of plugins no longer in SKILL_PLUGINS are stopped; unrelated jobs and folders stay.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
me="${USER:-$(id -un)}"
agents="$T/home/Library/LaunchAgents"
mkdir -p "$agents" "$T/home/orca-skills/oldplug/.claude/skills"
touch "$agents/com.$me.orca-skill-sync.oldplug.plist" "$agents/com.$me.other-job.plist" "$agents/com.apple.foo.plist"
run_install
expect "exits 0 when it cleans up a leftover job" "exit $RC: $OUT" rc_is_zero
expect "stops and reports the job of a removed plugin" "out: $OUT" out_has "stopped the sync job of oldplug, which is no longer in SKILL_PLUGINS"
expect "says how to remove the mirrored folder" "out: $OUT" out_has "rm -rf \"$T/home/orca-skills/oldplug\""
expect "says how to uninstall the plugin" "out: $OUT" out_has "claude plugin uninstall oldplug --scope user"
expect "removes that job's plist" "out: $OUT" absent "$agents/com.$me.orca-skill-sync.oldplug.plist"
expect "leaves the factory jobs of configured plugins" "out: $OUT" exists "$agents/com.$me.orca-skill-sync.agent-skills.plist"
expect "leaves an unrelated job with the same prefix" "out: $OUT" exists "$agents/com.$me.other-job.plist"
expect "leaves another vendor's job" "out: $OUT" exists "$agents/com.apple.foo.plist"
expect "leaves the removed plugin's mirrored folder" "out: $OUT" exists "$T/home/orca-skills/oldplug"
rm -rf "$T"

# 5. A failed marketplace add is not fatal if the install then works.
new_sandbox
cache claude-plugins-official mattpocock-skills
STUB_FAIL_MARKETPLACE=1 run_install
expect "carries on when the marketplace was already added" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

# 6. No Claude Code: stops before changing anything.
new_sandbox
rm "$T/stub/claude"
OUT="$(HOME="$T/home" PATH="$T/stub:/usr/bin:/bin:/usr/sbin:/sbin" "$T/repo/scripts/install.sh" 2>&1)"; RC=$?
if PATH="/usr/bin:/bin:/usr/sbin:/sbin" command -v claude >/dev/null; then
  echo "  skip  no-Claude-Code test: a claude exists in /usr/bin or /bin"
else
  expect "exits non-zero without Claude Code" "exit $RC: $OUT" rc_not_zero
  expect "says Claude Code is missing" "out: $OUT" out_has "Claude Code not found"
  expect "changes nothing before stopping (no scripts installed)" "out: $OUT" absent "$T/home/bin"
fi
rm -rf "$T"

# 7. --uninstall does not need Claude Code and does not touch plugins.
new_sandbox
mkdir -p "$T/home/bin"
cp "$repo/scripts/orca-skill-sync.sh" "$T/home/bin/orca-skill-sync.sh"
OUT="$(HOME="$T/home" PATH="$T/stub:/usr/bin:/bin:/usr/sbin:/sbin" "$T/repo/scripts/install.sh" --uninstall 2>&1)"; RC=$?
expect "--uninstall works as before" "exit $RC: $OUT" rc_is_zero
expect "--uninstall reports the jobs stopped" "out: $OUT" out_has "sync jobs stopped"
expect "--uninstall makes no claude calls" "calls: $(calls)" is_empty_file "$T/calls"
rm -rf "$T"

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
