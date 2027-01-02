#!/usr/bin/env bash
# Tests for scripts/install.sh with a stubbed `claude` and `launchctl` and a temporary home
# folder, so nothing real is installed or loaded. Run: bash tests/install.test.sh (macOS).

set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
passes=0
failures=0
REAL_GIT="$(command -v git)"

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
# not_in_files <text> <file...>: passes when none of the files contains the text.
not_in_files() { local text="$1"; shift; ! grep -qF -- "$text" "$@" 2>/dev/null; }
not_out_has() { ! out_has "$1"; }
call_has() { grep -qxF -- "$1" "$T/calls"; }
call_lacks() { ! grep -qF -- "$1" "$T/calls"; }
is_empty_file() { [[ ! -s "$1" ]]; }
exists() { [[ -e "$1" ]]; }
not_exists() { [[ ! -e "$1" ]]; }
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
  cp -R "$repo/bots" "$T/repo/bots"
  cp "$repo/config.example.env" "$T/repo/config.env"
  sed -i.bak -e 's/^GITHUB_DEFAULT_ACCOUNT=.*/GITHUB_DEFAULT_ACCOUNT=test-coder/' -e 's/^GITHUB_REVIEWER_ACCOUNT=.*/GITHUB_REVIEWER_ACCOUNT=test-reviewer/' "$T/repo/config.env"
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
case "$*" in
  "plugin install "*" --scope local"|"plugin update "*" --scope local")
    echo "cwd $(pwd -P) $*" >> "$STUB_ENV_LOG"
    [ "$2" = install ] && [ "$3" = "$STUB_FAIL_INSTALL" ] && exit 1
    [ "$2" = update ] && [ "$3" = "$STUB_FAIL_UPDATE" ] && exit 1
    v=""; for pair in $STUB_LOCAL_VERSIONS; do [ "${pair%%=*}" = "${3%@*}" ] && v="${pair#*=}"; done
    mkdir -p .claude "$HOME/.claude/plugins"
    ID="$3" V="$v" DIR="$(pwd -P)" perl -MJSON::PP -e '
      my $f = "$ENV{HOME}/.claude/plugins/installed_plugins.json"; my $d = { version => 2, plugins => {} };
      if (open my $h, "<", $f) { local $/; $d = decode_json(<$h>) }
      my $l = $d->{plugins}{$ENV{ID}} ||= [];
      my ($e) = grep { $_->{scope} eq "local" && $_->{projectPath} eq $ENV{DIR} } @$l;
      push @$l, $e = { scope => "local", projectPath => $ENV{DIR} } unless $e;
      $e->{version} = $ENV{V} || "3.0.0";
      open my $o, ">", $f or die; print $o encode_json($d)'
    exit 0 ;;
esac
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
  # node: prints $STUB_NODE_VERSION (default v22.1.0). Remove the file to simulate no Node.js.
  # shellcheck disable=SC2016  # the $ must reach the stub unexpanded
  printf '#!/bin/sh\necho "${STUB_NODE_VERSION:-v22.1.0}"\n' > "$T/stub/node"
  # git: clone/fetch/reset/rev-parse --short act on a pretend Stitch repo, so the tests never touch
  # the network; everything else (git init, ...) goes to the real git.
  #   STUB_FAIL_CLONE / STUB_FAIL_FETCH make that step fail; STUB_GIT_SHA is the commit it reports;
  #   STUB_GIT_NEW names a skill the next fetch adds.
  cat > "$T/stub/git" <<GITSTUB
#!/bin/sh
echo "git \$*" >> "\$STUB_LOG"
case "\$*" in
  "clone "*)
    [ -n "\$STUB_FAIL_CLONE" ] && exit 1
    for last; do :; done
    mkdir -p "\$last/.git" "\$last/plugins/stitch-design/skills/design-md" "\$last/plugins/stitch-design/skills/extract-design-md" "\$last/.agents/skills/hidden"
    echo "design-md" > "\$last/plugins/stitch-design/skills/design-md/SKILL.md"
    echo "extract" > "\$last/plugins/stitch-design/skills/extract-design-md/SKILL.md"
    echo "must not be mirrored" > "\$last/.agents/skills/hidden/SKILL.md"
    exit 0 ;;
  "-C "*" fetch "*)
    [ -n "\$STUB_FAIL_FETCH" ] && exit 1
    if [ -n "\$STUB_GIT_NEW" ]; then
      mkdir -p "\$2/plugins/stitch-design/skills/\$STUB_GIT_NEW"
      echo "new" > "\$2/plugins/stitch-design/skills/\$STUB_GIT_NEW/SKILL.md"
    fi
    exit 0 ;;
  "-C "*" reset "*) exit 0 ;;
  "-C "*" rev-parse --short HEAD") echo "\${STUB_GIT_SHA:-abc1234}"; exit 0 ;;
esac
exec $REAL_GIT "\$@"
GITSTUB
  # orca: a pretend Orca CLI, so a test never touches the real Orca. Bots come from $STUB_BOTS; each bot's
  # own tools live in $STUB_ORCA_STATE/own-<bot> as "name<TAB>command". STUB_FAIL_ORCA_ADD makes `tools add`
  # fail, echoing the command like a chatty real error would.
  mkdir -p "$T/orca-state"
  cat > "$T/stub/orca" <<'ORCASTUB'
#!/bin/sh
echo "orca $*" >> "$STUB_ORCA_LOG"
own_file() { echo "$STUB_ORCA_STATE/own-$1"; }
if [ "$1 $2" = "bot list" ]; then
  [ -n "$STUB_ORCA_DOWN" ] && exit 1
  printf '{"ok":true,"result":{"bots":['
  sep=""; for b in $STUB_BOTS; do printf '%s{"name":"%s"}' "$sep" "$b"; sep=","; done
  printf ']}}\n'; exit 0
fi
if [ "$1 $2" = "repo list" ]; then
  printf '{"ok":true,"result":{"repos":['
  sep=""; if [ -f "$STUB_ORCA_STATE/repos" ]; then while IFS= read -r r; do printf '%s{"path":"%s"}' "$sep" "$r"; sep=","; done < "$STUB_ORCA_STATE/repos"; fi
  printf ']}}\n'; exit 0
fi
if [ "$1 $2" = "repo add" ]; then
  [ -n "$STUB_FAIL_REPO_ADD" ] && { echo "could not add"; exit 1; }
  echo "$4" >> "$STUB_ORCA_STATE/repos"; exit 0
fi
if [ "$1 $2" = "bot set" ]; then
  [ -n "$STUB_FAIL_BOT_SET" ] && { echo "could not set"; exit 1; }
  exit 0
fi
if [ "$1 $2" = "bot tools" ]; then
  case "$3" in
    add)
      [ -n "$STUB_FAIL_ORCA_ADD" ] && { echo "could not add: $4"; exit 1; }
      printf '%s\t%s\n' "$6" "$4" >> "$(own_file "$8")"; exit 0 ;;
    rm)
      f="$(own_file "$6")"; [ -f "$f" ] && grep -v "^$4	" "$f" > "$f.new"; mv "$f.new" "$f" 2>/dev/null; exit 0 ;;
    --bot)
      printf '{"ok":true,"result":{"own":['
      sep=""
      if [ -f "$(own_file "$4")" ]; then
        while IFS='	' read -r n c; do printf '%s{"name":"%s","detail":"%s","remote":false}' "$sep" "$n" "$c"; sep=","; done < "$(own_file "$4")"
      fi
      printf ']}}\n'; exit 0 ;;
  esac
fi
exit 0
ORCASTUB
  chmod +x "$T/stub/claude" "$T/stub/launchctl" "$T/stub/node" "$T/stub/git" "$T/stub/orca"
}

# run_install: runs the sandboxed install.sh; sets OUT and RC.
run_install() {
  # The ambient CLAUDE_CONFIG_DIR (an Orca terminal sets one) must not leak in; a test sets CCD to simulate it.
  OUT="$(env -u CLAUDE_CONFIG_DIR ${CCD:+CLAUDE_CONFIG_DIR="$CCD"} \
    HOME="$T/home" PATH="$T/stub:${TEST_PATH:-$PATH}" STUB_LOG="$T/calls" STUB_ENV_LOG="$T/env" \
    STUB_FAIL_INSTALL="${STUB_FAIL_INSTALL:-}" STUB_FAIL_MARKETPLACE="${STUB_FAIL_MARKETPLACE:-}" \
    STUB_FAIL_UPDATE="${STUB_FAIL_UPDATE:-}" STUB_NEW_VERSION="${STUB_NEW_VERSION:-}" STUB_LOCAL_VERSIONS="${STUB_LOCAL_VERSIONS:-azure=3.0.0 environments=1.0.0}" \
    ORCA_CLI_COMMAND="${TEST_ORCA:-$T/stub/orca}" STUB_ORCA_LOG="$T/orca-calls" STUB_ORCA_STATE="$T/orca-state" \
    STUB_BOTS="${STUB_BOTS-Planner Coder Reviewer Designer}" STUB_FAIL_ORCA_ADD="${STUB_FAIL_ORCA_ADD:-}" STUB_ORCA_DOWN="${STUB_ORCA_DOWN:-}" STUB_FAIL_REPO_ADD="${STUB_FAIL_REPO_ADD:-}" STUB_FAIL_BOT_SET="${STUB_FAIL_BOT_SET:-}" \
    STUB_FAIL_CLONE="${STUB_FAIL_CLONE:-}" STUB_FAIL_FETCH="${STUB_FAIL_FETCH:-}" \
    STUB_GIT_SHA="${STUB_GIT_SHA:-abc1234}" STUB_GIT_NEW="${STUB_GIT_NEW:-}" STUB_NODE_VERSION="${STUB_NODE_VERSION:-v22.1.0}" \
    "${REPO_DIR:-$T/repo}/scripts/install.sh" "$@" 2>&1)"
  RC=$?
}

cache() { mkdir -p "$T/home/.claude/plugins/cache/$1/$2/1.0.0"; }
# Every plugin in the example config is installed already.
cache_all() {
  cache claude-plugins-official mattpocock-skills
  cache addy-agent-skills agent-skills
  cache demolab demolab
  cache googlechrome modern-web-guidance
}
calls() { cat "$T/calls"; }
orca_calls() { cat "$T/orca-calls" 2>/dev/null; }
orca_has() { grep -qF -- "$1" "$T/orca-calls" 2>/dev/null; }
orca_lacks() { ! orca_has "$1"; }
own_has() { grep -qxF -- "$2" "$T/orca-state/own-$1" 2>/dev/null; }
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
cache_all
run_install
expect "exits 0 when nothing is missing" "exit $RC: $OUT" rc_is_zero
expect "installs nothing and adds no marketplace when nothing is missing" "calls: $(calls)" call_lacks 'plugin install'
expect "adds no marketplace when nothing is missing" "calls: $(calls)" call_lacks 'marketplace add'
rm -rf "$T"

# 3. A plugin from a built-in marketplace needs no marketplace add.
new_sandbox
cache_all
rm -rf "$T/home/.claude/plugins/cache/claude-plugins-official"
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
OUT="$(HOME="$T/home" ORCA_CLI_COMMAND="$T/stub/orca" PATH="$T/stub:/usr/bin:/bin:/usr/sbin:/sbin" "$T/repo/scripts/install.sh" 2>&1)"; RC=$?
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
OUT="$(HOME="$T/home" ORCA_CLI_COMMAND="$T/stub/orca" PATH="$T/stub:/usr/bin:/bin:/usr/sbin:/sbin" "$T/repo/scripts/install.sh" --uninstall 2>&1)"; RC=$?
expect "--uninstall works as before" "exit $RC: $OUT" rc_is_zero
expect "--uninstall reports the jobs stopped" "out: $OUT" out_has "sync jobs stopped"
expect "--uninstall makes no claude calls" "calls: $(calls)" is_empty_file "$T/calls"
rm -rf "$T"

# 8. The Designer's skills: demolab and Modern Web Guidance plugins, and Stitch's from git.
new_sandbox
cache claude-plugins-official mattpocock-skills
cache addy-agent-skills agent-skills
run_install
expect "adds the demolab marketplace" "calls: $(calls)" call_has 'claude plugin marketplace add google-gemini/demolab'
expect "adds the Modern Web Guidance marketplace" "calls: $(calls)" call_has 'claude plugin marketplace add GoogleChrome/modern-web-guidance'
expect "installs demolab at user scope" "calls: $(calls)" call_has 'claude plugin install demolab@demolab --scope user'
expect "installs Modern Web Guidance at user scope" "calls: $(calls)" call_has 'claude plugin install modern-web-guidance@googlechrome --scope user'
expect "mirrors demolab" "out: $OUT" exists "$T/home/orca-skills/demolab/.plugin-version"
expect "mirrors Modern Web Guidance" "out: $OUT" exists "$T/home/orca-skills/modern-web-guidance/.plugin-version"
expect "starts a sync job for each of them" "out: $OUT" exists "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.demolab.plist"
expect "lists the new skill folders to link in Orca" "out: $OUT" out_has "$T/home/orca-skills/modern-web-guidance"
rm -rf "$T"

new_sandbox
cache_all
STUB_NEW_VERSION="modern-web-guidance=1.0.5" run_install
expect "updates Modern Web Guidance like the other plugins" "out: $OUT" out_has "updated modern-web-guidance@googlechrome from 1.0.0 to 1.0.5"
expect "mirrors its new version in the same run" "out: $OUT" \
  grep -qx 1.0.5 "$T/home/orca-skills/modern-web-guidance/.plugin-version"
rm -rf "$T"

# 9. Stitch's skills: a git source, mirrored like a plugin.
new_sandbox
cache_all
run_install
skills="$T/home/orca-skills/stitch-skills/.claude/skills"
expect "downloads the Stitch repository over https, shallow" "calls: $(calls)" \
  grep -qF "git clone -q --depth 1 https://github.com/google-labs-code/stitch-skills" "$T/calls"
expect "mirrors the Stitch skills into a folder Orca can link" "out: $OUT" exists "$skills/design-md/SKILL.md"
expect "flattens skills from every plugin folder" "out: $OUT" exists "$skills/extract-design-md/SKILL.md"
expect "does not mirror skills from hidden folders" "out: $OUT" absent "$skills/hidden"
expect "records the commit as the version" "out: $OUT" grep -qx abc1234 "$T/home/orca-skills/stitch-skills/.plugin-version"
expect "says what it mirrored" "out: $OUT" out_has "skills from stitch-skills abc1234"
expect "starts an hourly job for it" "out: $OUT" exists "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.stitch-skills.plist"
expect "the job carries the git source" "out: $OUT" grep -qF "https://github.com/google-labs-code/stitch-skills" "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.stitch-skills.plist"
expect "lists the Stitch folder to link in Orca" "out: $OUT" out_has "$T/home/orca-skills/stitch-skills"
expect "does not stop the Stitch job as a leftover" "out: $OUT" not_out_has "stopped the sync job of stitch-skills"
# Re-run: it updates the clone and mirrors the new commit and skill.
STUB_GIT_SHA=def5678 STUB_GIT_NEW=newstitch run_install
expect "a re-run fetches instead of cloning again" "calls: $(calls)" grep -qF "fetch -q --depth 1 origin" "$T/calls"
expect "a re-run mirrors the new commit" "out: $OUT" grep -qx def5678 "$T/home/orca-skills/stitch-skills/.plugin-version"
expect "a re-run mirrors a skill added upstream" "out: $OUT" exists "$skills/newstitch/SKILL.md"
# A failed update keeps the old mirror and does not stop the run.
STUB_FAIL_FETCH=1 STUB_GIT_SHA=zzz9999 run_install
expect "a failed Stitch update still exits 0" "exit $RC: $OUT" rc_is_zero
expect "a failed Stitch update keeps the mirrored skills" "out: $OUT" exists "$skills/newstitch/SKILL.md"
rm -rf "$T"

new_sandbox
cache_all
STUB_FAIL_CLONE=1 run_install
expect "a first Stitch download that fails stops with a clear message" "exit $RC: $OUT" rc_not_zero
expect "names the source and what to do" "out: $OUT" out_has "could not download or mirror stitch-skills from https://github.com/google-labs-code/stitch-skills"
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's#^SKILL_GIT_SOURCES=.*#SKILL_GIT_SOURCES="stitch=git@github.com:x/y.git"#' "$T/repo/config.env"
run_install
expect "refuses a git source that is not https" "exit $RC: $OUT" rc_not_zero
expect "says what shape is expected" "out: $OUT" out_has "must be name=https://"
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's#^SKILL_GIT_SOURCES=.*#SKILL_GIT_SOURCES=""#' "$T/repo/config.env"
run_install
expect "works with no git sources" "exit $RC: $OUT" rc_is_zero
expect "makes no git clone then" "calls: $(calls)" call_lacks 'git clone'
rm -rf "$T"

# 10. Node.js 22 or newer: a warning, never a stop.
new_sandbox
cache_all
run_install
expect "no Node warning with Node 22" "out: $OUT" not_out_has "Node.js"
rm -rf "$T"

new_sandbox
cache_all
STUB_NODE_VERSION=v20.11.1 run_install
expect "warns about Node 20" "out: $OUT" out_has "Node.js 20 found, but the Designer needs 22 or newer"
expect "names what needs Node" "out: $OUT" out_has "Modern Web Guidance and the DESIGN.md lint"
expect "still succeeds with an old Node" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

new_sandbox
cache_all
rm "$T/stub/node"
TEST_PATH="/usr/bin:/bin:/usr/sbin:/sbin" run_install
if PATH="/usr/bin:/bin:/usr/sbin:/sbin" command -v node >/dev/null; then
  echo "  skip  no-Node test: a node exists in /usr/bin or /bin"
else
  expect "warns when Node.js is missing" "out: $OUT" out_has "Node.js not found. The Designer needs Node.js 22 or newer"
  expect "and says the Azure hook blocks nothing without it" "out: $OUT" \
    out_has "The Architect's Azure hook runs on Node.js too: without it nothing is blocked"
  expect "still succeeds without Node.js" "exit $RC: $OUT" rc_is_zero
fi
rm -rf "$T"

# 11. The optional Stitch key is never printed or passed on.
new_sandbox
cache_all
sed -i.bak 's#^STITCH_API_KEY=.*#STITCH_API_KEY="sk-test-never-print-me"#' "$T/repo/config.env"
run_install
expect "never prints the Stitch key" "out: $OUT" not_out_has "sk-test-never-print-me"
expect "says a key is set, without showing it" "out: $OUT" out_has "STITCH_API_KEY is set in config.env (not shown)"
expect "does not pass the key to claude or git" "calls and env: $(calls) $(env_calls)" \
  not_in_files "sk-test-never-print-me" "$T/calls" "$T/env"
expect "does not write the key into a launchd job" "out: $OUT" \
  not_in_files "sk-test-never-print-me" "$T/home/Library/LaunchAgents"/*
rm -rf "$T"

new_sandbox
cache_all
run_install
expect "says no key is set and what happens then" "out: $OUT" out_has "STITCH_API_KEY is not set: the Designer will build HTML prototypes"
expect "the example config has an empty key and the key line is documented" "config" grep -q '^STITCH_API_KEY=""$' "$repo/config.example.env"
rm -rf "$T"

# 12. A leftover job of a git source that was removed from config.env is stopped, a configured one is not.
new_sandbox
cache_all
agents="$T/home/Library/LaunchAgents"
me="${USER:-$(id -un)}"
mkdir -p "$agents"
echo x > "$agents/com.$me.orca-skill-sync.old-source.plist"
run_install
expect "stops the job of a removed git source" "out: $OUT" absent "$agents/com.$me.orca-skill-sync.old-source.plist"
expect "leaves the configured Stitch job" "out: $OUT" exists "$agents/com.$me.orca-skill-sync.stitch-skills.plist"
rm -rf "$T"

# 13. Removing a git source: its job is stopped with a hint that fits (no claude plugin uninstall).
new_sandbox
cache_all
sed -i.bak 's#^SKILL_GIT_SOURCES=.*#SKILL_GIT_SOURCES="stitch-skills=https://github.com/google-labs-code/stitch-skills extra-src=https://example.com/x/extra"#' "$T/repo/config.env"
run_install
expect "a second git source gets its own job" "out: $OUT" exists "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.extra-src.plist"
sed -i.bak 's#^SKILL_GIT_SOURCES=.*#SKILL_GIT_SOURCES="stitch-skills=https://github.com/google-labs-code/stitch-skills"#' "$T/repo/config.env"
run_install
expect "stops the job of the removed git source" "out: $OUT" absent "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.extra-src.plist"
expect "says it is no longer in SKILL_GIT_SOURCES" "out: $OUT" out_has "stopped the sync job of extra-src, which is no longer in SKILL_GIT_SOURCES"
expect "hints how to remove the mirror and the download" "out: $OUT" \
  out_has "rm -rf \"$T/home/orca-skills/extra-src\" \"$T/home/.cache/orca-skill-sync/extra-src\""
expect "does not suggest claude plugin uninstall for a git source" "out: $OUT" not_out_has "claude plugin uninstall extra-src"
expect "leaves the download in place" "out: $OUT" exists "$T/home/.cache/orca-skill-sync/extra-src"
expect "keeps the Stitch job" "out: $OUT" exists "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.stitch-skills.plist"
rm -rf "$T"

# 14. MCP servers are registered per bot through Orca's per-bot tools.
chrome="npx -y chrome-devtools-mcp@latest"
new_sandbox
cache_all
run_install
expect "registers Chrome DevTools for the Reviewer" "orca: $(orca_calls)" \
  orca_has "orca bot tools add $chrome --name chrome-devtools --bot Reviewer"
expect "says so" "out: $OUT" out_has "registered chrome-devtools for Reviewer"
expect "the Reviewer now has it" "orca: $(orca_calls)" own_has Reviewer "chrome-devtools	$chrome"
expect "registers nothing for the other bots" "orca: $(orca_calls)" orca_lacks "tools --bot Planner"
expect "skips Stitch for the Designer without a key, and says why" "out: $OUT" \
  out_has "skipped stitch for Designer: it needs STITCH_API_KEY"
expect "does not add Stitch without a key" "orca: $(orca_calls)" orca_lacks "mcp-remote"
# A second run: already registered, nothing is added or removed.
: > "$T/orca-calls"
run_install
expect "a re-run reports it as already registered" "out: $OUT" out_has "chrome-devtools is already registered for Reviewer"
expect "a re-run adds nothing" "orca: $(orca_calls)" orca_lacks "tools add"
expect "a re-run removes nothing" "orca: $(orca_calls)" orca_lacks "tools rm"
# The command changes in config.env: the old one is replaced.
sed -i.bak 's#chrome-devtools-mcp@latest#chrome-devtools-mcp@1.2.3#' "$T/repo/config.env"
: > "$T/orca-calls"
run_install
expect "a changed command is replaced" "out: $OUT" out_has "updated chrome-devtools for Reviewer"
expect "the old one is removed first" "orca: $(orca_calls)" orca_has "orca bot tools rm chrome-devtools --bot Reviewer"
expect "the new one is added" "orca: $(orca_calls)" orca_has "chrome-devtools-mcp@1.2.3 --name chrome-devtools --bot Reviewer"
expect "the Reviewer has only the new one" "orca: $(orca_calls)" own_has Reviewer "chrome-devtools	npx -y chrome-devtools-mcp@1.2.3"
rm -rf "$T"

new_sandbox
cache_all
STUB_BOTS="Planner Coder" run_install
expect "skips a bot that does not exist and registers nothing" "orca: $(orca_calls)" orca_lacks "tools add"
expect "says which bots to create and to run install.sh again" "out: $OUT" \
  out_has "bots not created in Orca yet: Architect, Designer, Reviewer. Create them, then run ./scripts/install.sh again"
expect "still succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

# 15. The Stitch key: registered for the Designer only when set, and never printed.
new_sandbox
cache_all
sed -i.bak 's#^STITCH_API_KEY=.*#STITCH_API_KEY="sk-stitch-secret-1234"#' "$T/repo/config.env"
run_install
expect "registers Stitch for the Designer when a key is set" "out: $OUT" out_has "registered stitch for Designer"
expect "passes the key to Orca in the command" "orca: $(orca_calls)" \
  orca_has "npx -y mcp-remote https://stitch.googleapis.com/mcp --header X-Goog-Api-Key:sk-stitch-secret-1234 --name stitch --bot Designer"
expect "never prints the key" "out: $OUT" not_out_has "sk-stitch-secret-1234"
expect "does not give Stitch to the Reviewer" "orca: $(orca_calls)" orca_lacks "mcp-remote https://stitch.googleapis.com/mcp --header X-Goog-Api-Key:sk-stitch-secret-1234 --name stitch --bot Reviewer"
expect "keeps the key out of claude, git and launchd" "files" \
  not_in_files "sk-stitch-secret-1234" "$T/calls" "$T/env" "$T/home/Library/LaunchAgents"/*
run_install
expect "a re-run sees Stitch as already registered" "out: $OUT" out_has "stitch is already registered for Designer"
expect "and still never prints the key" "out: $OUT" not_out_has "sk-stitch-secret-1234"
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's#^STITCH_API_KEY=.*#STITCH_API_KEY="sk-stitch-secret-1234"#' "$T/repo/config.env"
STUB_FAIL_ORCA_ADD=1 run_install
expect "a failed registration is a warning, not a stop" "exit $RC: $OUT" rc_is_zero
expect "says which one failed" "out: $OUT" out_has "warning: could not register stitch for Designer"
expect "never prints the key, even when Orca echoes the command" "out: $OUT" not_out_has "sk-stitch-secret-1234"
expect "prints the manual command with a placeholder" "out: $OUT" \
  out_has "orca bot tools add 'npx -y mcp-remote https://stitch.googleapis.com/mcp --header X-Goog-Api-Key:<your Stitch API key>' --name stitch --bot Designer"
rm -rf "$T"

# 16. Without Orca's command line, or with Orca not running: warn, print the manual commands, go on.
new_sandbox
cache_all
sed -i.bak 's#^STITCH_API_KEY=.*#STITCH_API_KEY="sk-stitch-secret-1234"#' "$T/repo/config.env"
TEST_ORCA="$T/no-such-orca" run_install
expect "exits 0 without Orca's command line" "exit $RC: $OUT" rc_is_zero
expect "warns that it was not found" "out: $OUT" out_has "warning: Orca's command line"
expect "prints the Reviewer command to run by hand" "out: $OUT" \
  out_has "orca bot tools add '$chrome' --name chrome-devtools --bot Reviewer"
expect "prints the Stitch command without the key" "out: $OUT" out_has "X-Goog-Api-Key:<your Stitch API key>' --name stitch --bot Designer"
expect "never prints the key" "out: $OUT" not_out_has "sk-stitch-secret-1234"
expect "the skills were still installed and mirrored" "out: $OUT" exists "$T/home/orca-skills/mattpocock-skills/.plugin-version"
rm -rf "$T"

new_sandbox
cache_all
STUB_ORCA_DOWN=1 run_install
expect "warns when Orca can't be reached" "out: $OUT" out_has "warning: could not reach Orca"
expect "still exits 0" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's#^BOT_MCP_SERVERS=.*#BOT_MCP_SERVERS=""#' "$T/repo/config.env"
# (the example config's setting spans several lines; blank the rest too)
perl -0pi -e 's/BOT_MCP_SERVERS=""\n.*?\n"\n/BOT_MCP_SERVERS=""\n/s' "$T/repo/config.env"
run_install
expect "with no MCP servers configured it touches nothing in Orca" "orca: $(orca_calls)" orca_lacks "bot tools"
expect "and still exits 0" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

# 18. Orca setup: skill folders as projects, each bot's model, and which prompts changed.
new_sandbox
cache_all
STUB_BOTS="Planner Coder Reviewer" run_install
for f in mattpocock-skills agent-skills demolab modern-web-guidance stitch-skills; do
  expect "adds the $f folder as a project" "orca: $(orca_calls)" orca_has "orca repo add --path $T/home/orca-skills/$f --kind folder"
done
expect "never adds the parent folder" "orca: $(orca_calls)" orca_lacks "repo add --path $T/home/orca-skills --kind"
expect "sets the Planner's model" "orca: $(orca_calls)" orca_has "orca bot set --bot Planner --model claude-opus-5-6"
expect "sets the Coder's model" "orca: $(orca_calls)" orca_has "orca bot set --bot Coder --model claude-sonnet-5-6"
expect "says a prompt changed and which file to paste" "out: $OUT" out_has "Planner's prompt changed: paste out/planner/SOUL.md into Planner"
expect "a first run does not point to a kept prompt that was never confirmed" "out: $OUT" not_out_has "last confirmed"
expect "lists the prompts to paste" "out: $OUT" out_has "prompts to paste: Coder, Planner, Reviewer"
expect "says how to confirm" "out: $OUT" out_has "run ./scripts/install.sh --prompts-pasted"
ST="$T/home/.local/state/orca-software-factory/prompts"
expect "writes the prompts to paste to a log" "log" grep -q "planner: paste .*out/planner/SOUL.md into Planner" "$ST/prompts-to-paste.log"
expect "does not keep the prompt before it is confirmed" "state" not_exists "$ST/planner.md"
STUB_BOTS="Planner Coder Reviewer" run_install
expect "a re-run names the prompts again until they are confirmed" "out: $OUT" out_has "Planner's prompt changed"
expect "a re-run adds no project again" "out: $OUT" out_has "project agent-skills is already added"
expect "the log has each prompt once" "log" test "$(grep -c '^planner:' "$ST/prompts-to-paste.log")" = 1
STUB_BOTS="Planner Coder Reviewer" run_install --prompts-pasted
expect "confirming exits 0" "exit $RC: $OUT" rc_is_zero
expect "confirming says what it recorded" "out: $OUT" out_has "recorded 3 prompt(s) as pasted"
expect "confirming keeps the pasted prompt" "state" exists "$ST/planner.md"
expect "confirming clears the log" "state" not_exists "$ST/prompts-to-paste.log"
STUB_BOTS="Planner Coder Reviewer" run_install
expect "after confirming, the prompt is unchanged" "out: $OUT" out_has "Planner's prompt is unchanged"
expect "after confirming, no prompts are listed" "out: $OUT" not_out_has "prompts to paste"
run_install --prompts-pasted
expect "confirming with nothing waiting says so" "out: $OUT" out_has "no prompts are waiting"
echo "a changed line" >> "$T/repo/bots/planner/SOUL.md"
STUB_BOTS="Planner Coder Reviewer" run_install
expect "a changed prompt is reported" "out: $OUT" out_has "Planner's prompt changed"
expect "and points to the confirmed prompt" "out: $OUT" out_has "the one you last confirmed is kept in"
expect "the other prompts stay unchanged" "out: $OUT" out_has "Coder's prompt is unchanged"
run_install --prompts-pasted
expect "confirming a change keeps the previous prompt" "state" exists "$ST/planner.md.previous"
rm -rf "$T"

new_sandbox
cache_all
mv "$T/repo" "$T/re\\nal"   # a checkout path with a backslash and an "n": it must reach the log unchanged
REPO_DIR="$T/re\\nal" STUB_BOTS="Planner" run_install
expect "a backslash in the checkout path reaches the log unchanged" "log" grep -qF "paste $T/re\\nal/out/planner/SOUL.md into Planner" "$T/home/.local/state/orca-software-factory/prompts/prompts-to-paste.log"
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's/^GITHUB_REVIEWER_ACCOUNT=.*/GITHUB_REVIEWER_ACCOUNT=/' "$T/repo/config.env"
STUB_BOTS="Planner Coder Reviewer" run_install
expect "a failed render says why" "out: $OUT" out_has "Its last line: render-souls: set GITHUB_REVIEWER_ACCOUNT in config.env"
rm -rf "$T"

new_sandbox
cache_all
STUB_BOTS="Planner" run_install
expect "sets the model only of bots that exist" "orca: $(orca_calls)" orca_lacks "bot set --bot Coder"
expect "names the missing bots" "out: $OUT" out_has "bots not created in Orca yet: Architect, Coder, Designer, Reviewer."
expect "names them in one line only" "count $(grep -c "bots not created in Orca yet" <<< "$OUT")" test "$(grep -c "bots not created in Orca yet" <<< "$OUT")" = 1
expect "still succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

new_sandbox
cache_all
STUB_FAIL_BOT_SET=1 STUB_FAIL_REPO_ADD=1 run_install
expect "a failed model change only warns, with the command" "out: $OUT" out_has "by hand: orca bot set --bot Coder --model claude-sonnet-5-6"
expect "a failed project add only warns, with the command" "out: $OUT" out_has "by hand: orca repo add --path $T/home/orca-skills/agent-skills"
expect "still succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

new_sandbox
cache_all
TEST_ORCA="$T/stub/no-such-orca" run_install
expect "without the Orca command line it warns and lists the manual steps" "out: $OUT" out_has "so Orca was not set up. By hand:"
expect "the rest of the install still ran" "out: $OUT" exists "$T/home/orca-skills/agent-skills"
expect "and succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

# 17. The tests above never reach the real Orca.
expect "the example config lists the Reviewer's and the Designer's servers" "config" \
  grep -q '^Reviewer|chrome-devtools|npx -y chrome-devtools-mcp@latest$' "$repo/config.example.env"

# 20. Plugins for one bot only (BOT_PLUGINS): the Architect gets the cloud plugins in its own folder.
me="${USER:-$(id -un)}"
bot_home() {  # bot_home <folder> <name>: a bot's folder as Orca keeps it
  mkdir -p "$T/home/.orca/bots/$1"; printf '{"name":"%s"}\n' "$2" > "$T/home/.orca/bots/$1/bot.json"
}
arch_dir() { (cd "$T/home/.orca/bots/$1" && pwd -P); }
ran_in() { grep -qxF -- "cwd $1 $2" "$T/env"; }
snapshot() { (cd "$T/home/.orca/bots" && find planner coder -type f -exec cksum {} + | sort); }

new_sandbox
cache_all
bot_home planner Planner; bot_home coder Coder
run_install
expect "with no Architect yet, nothing is installed for it" "calls: $(calls)" call_lacks '--scope local'
expect "and its marketplace is not added" "calls: $(calls)" call_lacks 'cloud-agent-skills'
expect "and the skip is named with the other missing bots" "out: $OUT" out_has "bots not created in Orca yet: Architect."
expect "and it still succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

new_sandbox
cache_all
bot_home planner Planner; bot_home coder Coder; bot_home some-folder Architect
before="$(snapshot)"
user_settings='{"enabledPlugins":{"demolab@demolab":true}}'
mkdir -p "$T/home/.claude"; echo "$user_settings" > "$T/home/.claude/settings.json"
run_install
dir="$(arch_dir some-folder)"
expect "adds the cloud marketplace" "calls: $(calls)" call_has 'claude plugin marketplace add stratisd-labs/cloud-agent-skills'
for p in azure environments; do
  expect "installs $p in the Architect's folder, found by its name, for that folder only" "env: $(env_calls)" \
    ran_in "$dir" "plugin install $p@cloud-agent-skills --scope local"
  expect "updates $p there" "env: $(env_calls)" ran_in "$dir" "plugin update $p@cloud-agent-skills --scope local"
  expect "never installs $p for the user" "calls: $(calls)" call_lacks "plugin install $p@cloud-agent-skills --scope user"
done
expect "reports what the Architect has" "out: $OUT" out_has "Architect has azure@cloud-agent-skills 3.0.0"
expect "no old version warning for a current one" "out: $OUT" not_out_has "older than"
expect "the other bots' folders are unchanged" "diff" test "$(snapshot)" = "$before"
expect "the user settings are unchanged" "settings" test "$(cat "$T/home/.claude/settings.json")" = "$user_settings"
expect "no skill mirror or sync job for the cloud plugins" "home" not_exists "$T/home/orca-skills/azure"
expect "and no sync job" "home" not_exists "$T/home/Library/LaunchAgents/com.$me.orca-skill-sync.azure.plist"
run_install
expect "a second run succeeds" "exit $RC: $OUT" rc_is_zero
expect "a second run records each plugin once" "json" \
  test "$(grep -o '"projectPath"' "$T/home/.claude/plugins/installed_plugins.json" | wc -l | tr -d ' ')" = 2
expect "and leaves the other bots unchanged" "diff" test "$(snapshot)" = "$before"
rm -rf "$T"

# 21. An old pinned version is noticed and reported, and nothing of the owner's is changed.
new_sandbox
cache_all
bot_home architect Architect
mkdir -p "$T/home/.claude"
pinned='{"extraKnownMarketplaces":{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills","ref":"azure--v2.0.0"}}}}'
echo "$pinned" > "$T/home/.claude/settings.json"
STUB_LOCAL_VERSIONS="azure=2.0.0" STUB_FAIL_INSTALL="environments@cloud-agent-skills" run_install
expect "warns that azure is older than it needs" "out: $OUT" \
  out_has "warning: Architect has azure@cloud-agent-skills 2.0.0, older than the version 3 it needs"
expect "names the pin that holds it back" "out: $OUT" out_has "pins cloud-agent-skills to azure--v2.0.0"
expect "reports the plugin the pinned marketplace doesn't have" "out: $OUT" \
  out_has "warning: could not install environments@cloud-agent-skills for Architect"
expect "an old pin is a warning, not a stop" "exit $RC: $OUT" rc_is_zero
expect "the owner's pin is not changed" "settings" test "$(cat "$T/home/.claude/settings.json")" = "$pinned"
expect "adds a marketplace that is only declared, at its pinned version" "calls: $(calls)" \
  call_has 'claude plugin marketplace add stratisd-labs/cloud-agent-skills#azure--v2.0.0'
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
mkdir -p "$T/home/.claude/plugins"; echo '{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills"}}}' > "$T/home/.claude/plugins/known_marketplaces.json"
run_install
expect "does not add a marketplace that is already added" "calls: $(calls)" call_lacks 'marketplace add stratisd-labs'
# You change the pin in your settings: the marketplace is added again at it (changing the setting alone does nothing).
echo '{"extraKnownMarketplaces":{"cloud-agent-skills":{"source":{"source":"github","repo":"stratisd-labs/cloud-agent-skills","ref":"azure--v3.0.0"}}}}' > "$T/home/.claude/settings.json"
run_install
expect "adds the marketplace again when your pin changed" "calls: $(calls)" \
  call_has 'claude plugin marketplace add stratisd-labs/cloud-agent-skills#azure--v3.0.0'
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
STUB_FAIL_UPDATE="azure@cloud-agent-skills" STUB_LOCAL_VERSIONS="azure=2.0.0 environments=1.0.0" run_install
expect "a failed update warns and still checks the version" "out: $OUT" out_has "older than the version 3 it needs"
expect "and says the update failed" "out: $OUT" out_has "warning: update failed for azure@cloud-agent-skills"
rm -rf "$T"

new_sandbox
cache_all
bot_home "my bot's" Architect
STUB_FAIL_INSTALL="azure@cloud-agent-skills" STUB_FAIL_UPDATE="environments@cloud-agent-skills" run_install
quoted="'$(printf '%s' "$T/home/.orca/bots/my bot's" | sed "s/'/'\\\\''/g")'"
expect "the by-hand install command quotes the folder" "out: $OUT" \
  grep -qF -- "cd $quoted && claude plugin install azure@cloud-agent-skills --scope local" <<< "$OUT"
expect "the by-hand update command quotes it too" "out: $OUT" \
  grep -qF -- "cd $quoted && claude plugin update environments@cloud-agent-skills --scope local" <<< "$OUT"
expect "and the quoted command works" "cd" bash -c "cd $quoted"

# 22. A cloud plugin enabled for the user would reach every bot: say so, change nothing.
new_sandbox
cache_all
bot_home architect Architect
mkdir -p "$T/home/.claude"; echo '{"enabledPlugins":{"azure@cloud-agent-skills":true}}' > "$T/home/.claude/settings.json"
run_install
expect "warns that the other bots load it too" "out: $OUT" \
  out_has "warning: azure@cloud-agent-skills is enabled for your user, so every bot loads it"
rm -rf "$T"

new_sandbox
cache_all
sed -i.bak 's/^SKILL_PLUGINS="/SKILL_PLUGINS="azure@cloud-agent-skills /' "$T/repo/config.env"
run_install
expect "refuses a bot-only plugin that is also in SKILL_PLUGINS" "exit $RC: $OUT" rc_not_zero
expect "and says why" "out: $OUT" out_has "is also in SKILL_PLUGINS"
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
printf 'BOT_PLUGINS="Architect|azure@cloud-agent-skills"\n' >> "$T/repo/config.env"
run_install
expect "refuses a BOT_PLUGINS line of the wrong shape" "exit $RC: $OUT" rc_not_zero
expect "says the shape" "out: $OUT" out_has "must be bot|plugin@marketplace|oldest-major-version"
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
sed -i.bak '/^SKILL_MARKETPLACES=/s/ cloud-agent-skills=[^" ]*//' "$T/repo/config.env"
STUB_FAIL_INSTALL="azure@cloud-agent-skills" run_install
expect "a failed install of an unlisted marketplace says where to add it" "out: $OUT" \
  out_has "add it to SKILL_MARKETPLACES in config.env as cloud-agent-skills=owner/repo"
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
STUB_FAIL_INSTALL="azure@cloud-agent-skills" run_install
expect "with the marketplace listed there is no such hint" "out: $OUT" not_out_has "add it to SKILL_MARKETPLACES"
expect "an empty BOT_PLUGINS is not reported as missing" "out: $OUT" not_out_has "no BOT_PLUGINS line"
rm -rf "$T"

new_sandbox
cache_all
bot_home architect Architect
perl -0pi -e 's/^BOT_PLUGINS=".*?\n"\n//ms' "$T/repo/config.env"
run_install
expect "a config.env from before BOT_PLUGINS installs no bot plugin" "calls: $(calls)" call_lacks '--scope local'
expect "and says so, with what to copy" "out: $OUT" \
  out_has "no BOT_PLUGINS line in config.env, so no bot got its own plugins"
expect "and succeeds" "exit $RC: $OUT" rc_is_zero
rm -rf "$T"

# 18. The Designer's backend order (DESIGN_BACKENDS) reaches its prompt.
render_with() {  # render_with <DESIGN_BACKENDS value, or "unset"> -> OUT, RC
  sed -i.bak '/^DESIGN_BACKENDS=/d' "$T/repo/config.env"
  if [[ "$1" != unset ]]; then echo "DESIGN_BACKENDS=\"$1\"" >> "$T/repo/config.env"; fi
  OUT="$("$T/repo/scripts/render-souls.sh" 2>&1)"; RC=$?
}
designer_has() { grep -qF -- "$1" "$T/repo/out/designer/SOUL.md"; }

new_sandbox
render_with unset
expect "the default order is Stitch, Claude design, prototype" "out: $OUT" designer_has "in this order: \`stitch\`, then \`claude-design\`, then \`prototype\`."
expect "no placeholder is left in any prompt" "out: $OUT" not_in_files '{{' "$T"/repo/out/*/SOUL.md
render_with "claude-design stitch prototype"
expect "the order in config.env is used" "out: $OUT" designer_has "in this order: \`claude-design\`, then \`stitch\`, then \`prototype\`."
render_with "stitch"
expect "the prototype is added at the end when left out" "out: $OUT" designer_has "in this order: \`stitch\`, then \`prototype\`."
rm -rf "$T/repo/out"
render_with "stitch bogus"
expect "an unknown backend stops the render and names it" "out: $OUT" out_has "unknown backend 'bogus'"
expect "and nothing is rendered" "out: $OUT" not_exists "$T/repo/out/designer/SOUL.md"
render_with "prototype stitch"
expect "the prototype must come last" "out: $OUT" out_has "'prototype' must be last"
render_with "*"
expect "a * is reported as typed, not as file names" "out: $OUT" out_has "unknown backend '\*'"
render_with "stitch stitch"
expect "a repeated backend stops the render" "out: $OUT" out_has "'stitch' is listed twice"
# 19. The commit rule (spec #59): the Coder and the Designer write conventional commits, and the Reviewer checks them,
# only in a repo that asks; this repo asks through its CLAUDE.md and commitlint config.
soul_has() { grep -qiF -- "$2" "$repo/bots/$1/SOUL.md"; }
for bot in coder designer; do
  expect "the $bot prompt asks for conventional commits where the repo asks" "prompt" soul_has "$bot" "when the repo asks for conventional commits (it has a commitlint config, or its CLAUDE.md says to use them)"
  expect "the $bot prompt leaves other repos alone" "prompt" soul_has "$bot" "A repo that asks for neither keeps its own style"
  expect "the $bot prompt never adds the rule to a repo that doesn't ask" "prompt" soul_has "$bot" "never add the rule to a repo that doesn't ask for it"
done
# shellcheck disable=SC2016 # the backticks are part of the prompt text, not a command substitution
scope_rule='the scope is the bot'"'"'s name, for example `fix(coder): ...`'
expect "the Coder names the bot as the scope of a prompt change" "prompt" soul_has coder "$scope_rule"
expect "the Reviewer fails a commit that is not conventional, only where the repo asks" "prompt" soul_has reviewer "only in a repo that asks for conventional commits"
expect "the Reviewer names the commit" "prompt" soul_has reviewer "Either way, name the commit."
for bot in coder designer reviewer; do
  expect "the $bot prompt runs commitlint where the repo has a config" "prompt" soul_has "$bot" "Where the repo has a commitlint config, run it"
done
expect "the Coder and Designer prompts name the rules the shape alone misses" "prompt" soul_has coder "no full stop at the end"
expect "a prompt change is feat or fix, so the changelog shows it" "prompt" soul_has coder "the type is \`feat\` or \`fix\`"
expect "the Reviewer checks nothing in a repo that asks for neither" "prompt" soul_has reviewer "In a repo that asks for neither, do not check commit messages at all."
new_sandbox
render_with unset
for bot in coder designer reviewer; do
  expect "the rule reaches the rendered $bot prompt" "out: $OUT" grep -qF "conventional commit" "$T/repo/out/$bot/SOUL.md"
done
expect "this repo asks for conventional commits in its CLAUDE.md" "claude" grep -qF "Every commit is a conventional commit" "$repo/CLAUDE.md"
expect "and has a commitlint config" "config" test -f "$repo/commitlint.config.mjs"

rm -rf "$T"

# 22. The Architect bot (spec #81): it advises and never builds.
arch_has() { grep -qF -- "$1" "$T/repo/out/architect/SOUL.md"; }
yaml_keys() { sed -n 's/^\([a-z_]*\):.*/\1/p' "$repo/bots/$1/bot.yaml"; }
expect "its settings reference has the same keys as the Coder's" "keys: $(yaml_keys architect 2>&1)" \
  test "$(yaml_keys architect 2>/dev/null)" = "$(yaml_keys coder)"
expect "it runs on Opus" "yaml" grep -q '^model_id: claude-opus-5-6$' "$repo/bots/architect/bot.yaml"

new_sandbox
render_with unset
expect "the Architect's prompt renders" "out: $OUT" exists "$T/repo/out/architect/SOUL.md"
while IFS='|' read -r what words; do
  expect "the Architect prompt $what" "out/architect/SOUL.md lacks: $words" arch_has "$words"
done <<'WORDS'
starts only for the owner or a Planner the owner agreed to|only when the owner asks you, or when the Planner asks after the owner said yes
reads the project before it advises|CLAUDE.md, GLOSSARY.md, the decision records (ADRs), the repo's skills and the infrastructure code
lets the project's rules win|The project's rules win
fits the project's size|the size of the project
gives two or three options and one recommendation|two or three options, then one recommendation
gives costs as estimates with their assumptions|marked as an estimate, with its assumptions
answers a small question shortly|A small question gets a short answer
keeps extra ideas apart|Could be better
starts nothing from that list|Nothing on that list starts by itself
never designs around a rule|never design around it
never builds or changes a cloud|never write production code, open a PR or change anything in a cloud
says what it could not check|What I couldn't check
runs nothing that contacts Azure by default|run no command that contacts Azure
WORDS
rm -rf "$T"

new_sandbox
cache_all
STUB_BOTS="Architect" run_install
expect "sets the Architect's model" "orca: $(orca_calls)" orca_has "orca bot set --bot Architect --model claude-opus-5-6"
expect "names the Architect's prompt to paste" "out: $OUT" out_has "paste out/architect/SOUL.md into Architect"
rm -rf "$T"

# 23. How a decision is kept, and the shared skill repos (spec #81, stories 9 to 12).
shared_with() {  # shared_with <SHARED_SKILL_REPOS value, or "unset"> -> OUT, RC
  perl -0pi -e 's/^SHARED_SKILL_REPOS="[^"]*"\n//m' "$T/repo/config.env"
  if [[ "$1" != unset ]]; then printf 'SHARED_SKILL_REPOS="%s"\n' "$1" >> "$T/repo/config.env"; fi
  OUT="$("$T/repo/scripts/render-souls.sh" 2>&1)"; RC=$?
}

new_sandbox
render_with unset
expect "the example config's shared repo reaches the prompt" "out: $OUT" arch_has "- stratisd-labs/cloud-agent-skills: "
while IFS='|' read -r what words; do
  expect "the Architect prompt $what" "out/architect/SOUL.md lacks: $words" arch_has "$words"
done <<'WORDS'
says how a choice is kept|nothing, a decision record, a skill or both
tells a record from a skill|a choice someone may question later
prefers updating a skill|Prefer updating an existing skill to adding one
follows the repo's rules for skills|that repo's own rules for writing skills
only proposes the text|Only propose the text
leaves the adding to the Coder|the Coder adds it through the usual review
keeps rules in the project|Rules stay in the project
lets the project's rule win over a shared one|a project rule and a shared one disagree, the project's wins
keeps details out of a public repo|no client or project details
WORDS
shared_with "
acme/rules|how every service logs
  acme/web-rules | front end rules
"
expect "lists each shared repo with what it is for" "out: $OUT" arch_has "- acme/rules: how every service logs"
expect "trims the spaces around an entry" "out: $OUT" arch_has "- acme/web-rules: front end rules"
for value in "" unset; do
  shared_with "$value"
  expect "renders with the setting ${value:-empty}" "out: $OUT" rc_is_zero
  expect "says there is none (setting ${value:-empty})" "out: $OUT" arch_has "- None is configured."
done
for value in "acme/rules" "acme/rules|" "not-a-repo|something"; do
  rm -rf "$T/repo/out"
  shared_with "$value"
  expect "refuses the line '$value' and says the shape" "out: $OUT" out_has "SHARED_SKILL_REPOS: '$value' is not owner/repo|what it is for"
  expect "and renders nothing" "out: $OUT" not_exists "$T/repo/out/architect/SOUL.md"
done
rm -rf "$T"

new_sandbox
cache_all
STUB_BOTS="Architect" run_install
STUB_BOTS="Architect" run_install --prompts-pasted
printf 'SHARED_SKILL_REPOS="acme/rules|how every service logs"\n' >> "$T/repo/config.env"
STUB_BOTS="Architect" run_install
expect "adding a shared repo only needs the prompt pasted again" "out: $OUT" out_has "Architect's prompt changed"
rm -rf "$T"

# 24. Live Azure, only while the hook is active (spec #81, stories 14 to 16).
new_sandbox
cache_all
run_install
checker="$T/home/bin/check-bot-cloud.sh"
expect "the hook check is installed with the other scripts" "out: $OUT" test -x "$checker"
steps_out="$("$checker" steps 2>&1)"
expect "the installed check names itself in its verify step" "steps: $steps_out" grep -qF "bash \"$checker\" verify" <<< "$steps_out"
rm -rf "$T"

new_sandbox
render_with unset
expect "the Architect runs the installed check, starting with steps" "out: $OUT" arch_has "bash \"$HOME/bin/check-bot-cloud.sh\" steps"
while IFS='|' read -r what words; do
  expect "the Architect prompt $what" "out/architect/SOUL.md lacks: $words" arch_has "$words"
done <<'WORDS'
starts the check with steps every time|Every time, start with the steps command
never verifies alone|Never run verify alone
touches no Azure unless the check passes|Only RESULT: PASS lets you go on
says the hook needs Node.js|without Node.js it blocks nothing
asks before a subscription|Ask before you look at a subscription
only reads|Only read
keeps az in the Bash tool, which the hook watches|the hook watches only the Bash tool
runs no script or SDK code|Never run a script or SDK code against Azure
plans every change|Every change is a plan that the owner runs
does not get around a denial|never rephrase it, wrap it or reach it another way
counts a pasted bill as actual|actual cost, not an estimate
names the approved subscription in every call|az command and every Azure server tool call names the subscription the owner approved
never relies on the default subscription|never rely on the default one
makes no call that can't name it|If a call can't name the subscription, don't make it
reads no secret by command or tool|no command or Azure tool that returns a secret
counts app settings and connection strings as secrets|connection strings, app settings
asks which subscription when unsure|If you don't know which one, ask the owner
exempts the check's own calls|The calls the check in step 1 prints are the exception
never uses terraform or azd against Azure|never terraform, azd, Bicep or Azure PowerShell
checks again in a new session|also when the owner's yes arrives in a new session
WORDS
sed -i.bak 's#^BIN_DIR=.*#BIN_DIR="/opt/my tools"#' "$T/repo/config.env"
render_with unset
expect "the check's folder follows BIN_DIR" "out: $OUT" arch_has 'bash "/opt/my tools/check-bot-cloud.sh" steps'
sed -i.bak '/^BIN_DIR=/d' "$T/repo/config.env"
render_with unset
expect "a config.env without BIN_DIR gets the default folder" "out: $OUT" arch_has "bash \"$HOME/bin/check-bot-cloud.sh\" steps"
rm -rf "$T"

# 25. The Planner suggests the Architect and carries the choice into the spec (spec #81, stories 2, 3 and 12).
plan_has() { grep -qF -- "$1" "$T/repo/out/planner/SOUL.md"; }
new_sandbox
render_with unset
while IFS='|' read -r what words; do
  expect "the Planner prompt $what" "out/planner/SOUL.md lacks: $words" plan_has "$words"
done <<'WORDS'
names the decisions the Architect is for|a new service, a database, an environment, a hosting change or real cost
asks before involving the Architect|Do you want the Architect's advice first?
leaves other specs alone|A spec with none of these: don't mention the Architect
involves it only after a yes|@Architect the owner said yes
waits before it publishes or forwards|Until it hands back, don't publish or change the spec or ask about forwarding
continues where it stopped|continue where you stopped
puts the decision in the spec before forwarding|into the spec's implementation decisions before you ask about forwarding
makes an approved record or skill part of a ticket|part of a ticket, so the Coder adds it through the usual review
keeps details out of a shared repo's ticket|no client or project details and no link back
plans what the Architect hands over later|plan it as any other new request
takes a hand-back on a spec it did not ask about|also when you didn't ask for the advice
writes no record or skill itself|Write no record or skill file yourself for a decision the Architect advised on
carries the approved text into the sub-ticket|The sub-ticket that adds an approved record or skill carries the text and the file
makes the shared repo ticket its own spec|a spec of its own in that repo
WORDS
while IFS='|' read -r what words; do
  expect "the Architect prompt $what" "out/architect/SOUL.md lacks: $words" arch_has "$words"
done <<'WORDS'
hands back to the Planner|one "@Planner" post
hands back only after the owner chose|once the owner has chosen
gives the choice and why|the choice (or none) and why
hands over the approved text|the approved text with the file and repo it goes in
sends a picked idea to the Planner|picks an idea from Could be better
leaves the list alone until then|until the owner picks it
hands back whenever the advice was for a spec|The Planner asked you, or the advice was for a spec
hands back when nothing was chosen|wants none of the options, or there is nothing to choose
WORDS
rm -rf "$T"

echo
echo "$passes passed, $failures failed"
[[ "$failures" == 0 ]]
