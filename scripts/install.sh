#!/usr/bin/env bash
# install: put the factory's scripts in place and start the skill sync jobs.
#
# Usage:
#   ./scripts/install.sh              # install or update (safe to re-run)
#   ./scripts/install.sh --uninstall  # stop the sync jobs (mirrored skills and scripts stay)
#
# Reads config.env. Needs macOS (the sync jobs use launchd) and Claude Code.
# Any skill plugin in SKILL_PLUGINS that isn't installed yet is installed here,
# at user scope, so no project made from factory-repo-template is needed first.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$root/config.env"

say() { echo "install: $*"; }
die() { echo "install: $*" >&2; exit 1; }

mode="install"
case "${1:-}" in
  "") ;;
  --uninstall) mode="uninstall" ;;
  -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) die "unknown option '$1' (try --help)" ;;
esac

[[ "$(uname)" == "Darwin" ]] || die "macOS only: the sync jobs use launchd"
[[ -f "$config" ]] || die "no config.env. Run: cp config.example.env config.env, then fill it in."
export USER="${USER:-$(id -un)}"  # config.env uses $USER
set -a
# shellcheck source=/dev/null
source "$config"
set +a

: "${SKILL_PLUGINS:?set SKILL_PLUGINS in config.env}"
: "${ORCA_SKILLS_DIR:=$HOME/orca-skills}"
: "${SKILL_SYNC_INTERVAL:=3600}"
: "${BIN_DIR:=$HOME/bin}"
: "${LAUNCHD_LABEL_PREFIX:=com.$USER}"

read -r -a plugins <<< "$SKILL_PLUGINS"
read -r -a marketplaces <<< "${SKILL_MARKETPLACES:-}"
for entry in "${plugins[@]}"; do
  [[ "$entry" == *@* ]] || die "SKILL_PLUGINS entry '$entry' must be plugin@marketplace"
done
# (marketplaces can be empty: ${arr[@]} of an empty array is an error in bash 3.2 with set -u)
for pair in ${marketplaces[@]+"${marketplaces[@]}"}; do
  [[ "$pair" == *=* ]] || die "SKILL_MARKETPLACES entry '$pair' must be name=owner/repo"
done

# GitHub repo of a marketplace that isn't built in, from SKILL_MARKETPLACES. Empty if none.
marketplace_source() {
  local pair
  for pair in ${marketplaces[@]+"${marketplaces[@]}"}; do
    if [[ "${pair%%=*}" == "$1" ]]; then printf '%s' "${pair#*=}"; return; fi
  done
}

# Run orca-skill-sync.sh for one plugin@marketplace entry.
# (Written for the bash 3.2 that ships with macOS.)
run_sync() {
  local entry="$1" action="$2"
  local plugin="${entry%@*}" marketplace="${entry#*@}"
  env \
    PLUGIN="$plugin" \
    MARKETPLACE="$marketplace" \
    DEST="$ORCA_SKILLS_DIR/$plugin" \
    LABEL="$LAUNCHD_LABEL_PREFIX.orca-skill-sync.$plugin" \
    INTERVAL="$SKILL_SYNC_INTERVAL" \
    "$BIN_DIR/orca-skill-sync.sh" "$action"
}

# ── Uninstall ────────────────────────────────────────────────────────
if [[ "$mode" == "uninstall" ]]; then
  [[ -x "$BIN_DIR/orca-skill-sync.sh" ]] || die "$BIN_DIR/orca-skill-sync.sh not found; nothing to stop"
  for entry in "${plugins[@]}"; do
    run_sync "$entry" uninstall
  done
  say "sync jobs stopped. Mirrored skills in $ORCA_SKILLS_DIR and scripts in $BIN_DIR were left in place."
  exit 0
fi

# ── Tools ────────────────────────────────────────────────────────────
for tool in git zsh perl; do
  command -v "$tool" >/dev/null || die "$tool not found"
done
command -v claude >/dev/null || die "Claude Code not found. Install it from https://code.claude.com, sign in, then run this again. Nothing was changed."
command -v gh >/dev/null || say "warning: gh not found; the bots need it"

# ── Scripts ──────────────────────────────────────────────────────────
mkdir -p "$BIN_DIR"
for script in orca-skill-sync.sh orca-worktree-setup.sh; do
  install -m 755 "$root/scripts/$script" "$BIN_DIR/$script"
done
say "scripts installed in $BIN_DIR"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) say "note: $BIN_DIR is not on your PATH. Projects call it by full path, so this is optional." ;;
esac

# ── Plugins must be installed before they can be mirrored ────────────
# The mirror copies from Claude Code's plugin cache, which fills when a plugin is
# installed. Install any that are missing at user scope; they stay enabled.
# Run `claude plugin ...` the same way every time:
# - Without CLAUDE_CONFIG_DIR, so plugins land in ~/.claude. That is the folder checked below and
#   the one the sync jobs read. A terminal opened inside Orca points CLAUDE_CONFIG_DIR at one of
#   Orca's own Claude profiles, and the plugins would go there instead.
# - With GitHub's SSH addresses rewritten to HTTPS, through the environment of these commands
#   only (git 2.31+), so a network that blocks port 22 doesn't stop the download and your own
#   Git config is not touched.
claude_plugin() {
  env -u CLAUDE_CONFIG_DIR \
    GIT_CONFIG_COUNT=2 \
    GIT_CONFIG_KEY_0="url.https://github.com/.insteadOf" GIT_CONFIG_VALUE_0="git@github.com:" \
    GIT_CONFIG_KEY_1="url.https://github.com/.insteadOf" GIT_CONFIG_VALUE_1="ssh://git@github.com/" \
    claude plugin "$@"
}

if [[ -n "${CLAUDE_CONFIG_DIR:-}" ]]; then
  say "CLAUDE_CONFIG_DIR is set ($CLAUDE_CONFIG_DIR); ignoring it: plugins are installed in ~/.claude"
fi

for entry in "${plugins[@]}"; do
  plugin="${entry%@*}" marketplace="${entry#*@}"
  cache="$HOME/.claude/plugins/cache/$marketplace/$plugin"
  if compgen -G "$cache/*/" >/dev/null; then
    say "plugin already installed: $entry"
    continue
  fi
  source_repo="$(marketplace_source "$marketplace")"
  if [[ -n "$source_repo" ]]; then
    say "adding marketplace $source_repo"
    # Adding a marketplace that is already added may fail harmlessly; the install below decides.
    claude_plugin marketplace add "$source_repo" || say "note: 'claude plugin marketplace add $source_repo' failed; trying the install anyway"
  fi
  say "installing plugin $entry"
  if ! claude_plugin install "$entry" --scope user; then
    hint=""
    if [[ -z "$source_repo" ]]; then
      hint=" If '$marketplace' isn't a marketplace Claude Code already knows, add it to SKILL_MARKETPLACES in config.env as $marketplace=owner/repo, then run this again."
    fi
    die "could not install plugin $plugin: 'claude plugin install $entry --scope user' failed.$hint"
  fi
  compgen -G "$cache/*/" >/dev/null \
    || die "installed plugin $plugin, but nothing appeared in $cache"
done

# ── Sync jobs ────────────────────────────────────────────────────────
for entry in "${plugins[@]}"; do
  run_sync "$entry" install
done

# ── Next steps ───────────────────────────────────────────────────────
echo
say "done. Skill sources to link in Orca:"
for entry in "${plugins[@]}"; do
  echo "  $ORCA_SKILLS_DIR/${entry%@*}"
done
echo
echo "Next: ./scripts/render-souls.sh, then create the bots (see README, step 4)."
