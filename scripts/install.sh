#!/usr/bin/env bash
# install: put the factory's scripts in place and start the skill sync jobs.
#
# Usage:
#   ./scripts/install.sh              # install or update (safe to re-run)
#   ./scripts/install.sh --uninstall  # stop the sync jobs (mirrored skills and scripts stay)
#   ./scripts/install.sh --prompts-pasted  # confirm you pasted the prompts a run named (it names them on every run until then)
#
# Reads config.env. Needs macOS (the sync jobs use launchd) and Claude Code.
# Every run brings the setup in line with config.env, so running it again is how
# you update:
#   - a skill plugin in SKILL_PLUGINS that isn't installed is installed (user scope),
#   - an installed one is updated to its latest version (a failed update only warns),
#   - the bots' skill folders are mirrored from the newest version right away,
#   - skills from the git sources in SKILL_GIT_SOURCES (Stitch's) are downloaded or updated and mirrored,
#   - sync jobs of plugins and git sources no longer in config.env are stopped,
#   - for the bots that already exist in Orca: the skill folders are added as projects, each bot's model is
#     set, its MCP servers are registered, and the bots whose rendered prompt changed are named,
#   - the plugins in BOT_PLUGINS are installed or updated for their one bot's folder only, and a
#     version older than the line asks for is reported.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$root/config.env"

say() { echo "install: $*"; }
die() { echo "install: $*" >&2; exit 1; }

mode="install"
case "${1:-}" in
  "") ;;
  --uninstall) mode="uninstall" ;;
  --prompts-pasted) mode="prompts-pasted" ;;
  -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
  *) die "unknown option '$1' (try --help)" ;;
esac

[[ "$(uname)" == "Darwin" ]] || die "macOS only: the sync jobs use launchd"
[[ -f "$config" ]] || die "no config.env. Run: cp config.example.env config.env, then fill it in."
export USER="${USER:-$(id -un)}"  # config.env uses $USER
set -a
# shellcheck source=/dev/null
source "$config"
set +a

# The Stitch API key is only used to register the Stitch MCP server for the Designer, at the end.
# Keep it in a plain (not exported) variable and drop it from the environment, so no other command
# started below can see it, and it is never printed.
stitch_key="${STITCH_API_KEY:-}"
unset STITCH_API_KEY
stitch_key_set=0
[[ -n "$stitch_key" ]] && stitch_key_set=1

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
read -r -a git_sources <<< "${SKILL_GIT_SOURCES:-}"
for pair in ${git_sources[@]+"${git_sources[@]}"}; do
  [[ "$pair" == *=https://* && "${pair%%=*}" != "" ]] || die "SKILL_GIT_SOURCES entry '$pair' must be name=https://..."
done

# Plugins for one bot only: bot|plugin@marketplace|oldest-major-version, one per line.
bot_plugins=()
while IFS= read -r line; do
  [[ -z "${line//[[:space:]]/}" || "$line" == \#* ]] && continue
  [[ "$line" =~ ^[^|]+\|[^|@]+@[^|@]+\|[0-9]+$ ]] || die "BOT_PLUGINS line '$line' must be bot|plugin@marketplace|oldest-major-version"
  IFS='|' read -r _ entry _ <<< "$line"
  for other in "${plugins[@]}"; do
    [[ "$other" != "$entry" ]] || die "BOT_PLUGINS plugin '$entry' is also in SKILL_PLUGINS, which gives it to every bot. Remove it from one."
  done
  bot_plugins+=("$line")
done <<< "${BOT_PLUGINS:-}"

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

# The same for a skill source that is a public git repository (name=https-url).
run_git_sync() {
  local name="${1%%=*}" url="${1#*=}" action="$2"
  env \
    PLUGIN="$name" \
    GIT_SOURCE="$url" \
    DEST="$ORCA_SKILLS_DIR/$name" \
    LABEL="$LAUNCHD_LABEL_PREFIX.orca-skill-sync.$name" \
    INTERVAL="$SKILL_SYNC_INTERVAL" \
    "$BIN_DIR/orca-skill-sync.sh" "$action"
}

# ── Confirm pasted prompts ───────────────────────────────────────────
# A prompt a run named stays "to paste" until this is run: only then is the kept copy (what Orca has) updated.
prompt_state="${XDG_STATE_HOME:-$HOME/.local/state}/orca-software-factory/prompts"
if [[ "$mode" == "prompts-pasted" ]]; then
  log="$prompt_state/prompts-to-paste.log"
  [[ -f "$log" ]] || { say "no prompts are waiting to be pasted"; exit 0; }
  render_out="$("$root/scripts/render-souls.sh" 2>&1)" || die "./scripts/render-souls.sh failed (check config.env). Its last line: $(printf '%s\n' "$render_out" | tail -n 1)"
  n=0
  while read -r src _; do
    src="${src%:}"
    [[ -f "$root/out/$src/SOUL.md" ]] || continue
    kept="$prompt_state/$src.md"
    if [[ -f "$kept" ]] && ! cmp -s "$kept" "$root/out/$src/SOUL.md"; then cp "$kept" "$kept.previous"; fi
    cp "$root/out/$src/SOUL.md" "$kept"
    n=$((n + 1))
  done < "$log"
  rm -f "$log"
  say "recorded $n prompt(s) as pasted. The next run says they are unchanged until a prompt changes."
  exit 0
fi

# ── Uninstall ────────────────────────────────────────────────────────
if [[ "$mode" == "uninstall" ]]; then
  [[ -x "$BIN_DIR/orca-skill-sync.sh" ]] || die "$BIN_DIR/orca-skill-sync.sh not found; nothing to stop"
  for entry in "${plugins[@]}"; do
    run_sync "$entry" uninstall
  done
  for pair in ${git_sources[@]+"${git_sources[@]}"}; do
    run_git_sync "$pair" uninstall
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

# Node.js 22 or newer runs the Designer's commands: Modern Web Guidance (npx) and the DESIGN.md lint.
# Nothing in this script needs it, so a missing or old Node is a warning, not a stop.
node_major=""
if command -v node >/dev/null; then
  node_major="$(node --version 2>/dev/null | sed -n 's/^v\([0-9][0-9]*\)\..*/\1/p')"
fi
if [[ -z "$node_major" ]]; then
  say "warning: Node.js not found. The Designer needs Node.js 22 or newer for Modern Web Guidance and the DESIGN.md lint: install it from https://nodejs.org. The Architect's Azure hook runs on Node.js too: without it nothing is blocked"
elif (( node_major < 22 )); then
  say "warning: Node.js $node_major found, but the Designer needs 22 or newer for Modern Web Guidance and the DESIGN.md lint: update it from https://nodejs.org"
fi

# ── Scripts ──────────────────────────────────────────────────────────
mkdir -p "$BIN_DIR"
for script in orca-skill-sync.sh orca-worktree-setup.sh check-bot-cloud.sh; do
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

# Newest version folder name in a plugin's cache folder (numeric sort: 1.10.0 > 1.9.0).
newest_version() {
  local d
  for d in "$1"/*/; do
    [[ -d "$d" ]] && basename "$d"
  done | sort -V | tail -1
}

# Refresh a marketplace once per run, before its first plugin is updated.
refreshed=" "
refresh_marketplace() {
  case "$refreshed" in *" $1 "*) return ;; esac
  refreshed="$refreshed$1 "
  claude_plugin marketplace update "$1" </dev/null \
    || say "warning: could not refresh marketplace $1; updating from what is already downloaded"
}

for entry in "${plugins[@]}"; do
  plugin="${entry%@*}" marketplace="${entry#*@}"
  cache="$HOME/.claude/plugins/cache/$marketplace/$plugin"
  if compgen -G "$cache/*/" >/dev/null; then
    # Already installed: update it. stdin is closed so a confirmation that needs a person can't be
    # answered here; such an update counts as failed. -y is never passed.
    refresh_marketplace "$marketplace"
    before="$(newest_version "$cache")"
    if claude_plugin update "$entry" --scope user </dev/null; then
      after="$(newest_version "$cache")"
      if [[ "$after" != "$before" ]]; then
        say "updated $entry from $before to $after"
      else
        say "already up to date: $entry ($before)"
      fi
    else
      say "warning: update failed for $entry (kept $before). To try by hand: claude plugin update $entry --scope user"
    fi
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
  say "installed $entry ($(newest_version "$cache"))"
done

# ── Sync jobs ────────────────────────────────────────────────────────
# Installing a job mirrors the newest version first, so updated skills reach the bots in this run.
for entry in "${plugins[@]}"; do
  run_sync "$entry" install
done
# Git sources: a failed download stops the run, like a failed plugin install. An update that
# fails once the source was downloaded before only warns (the mirror script keeps its clone).
for pair in ${git_sources[@]+"${git_sources[@]}"}; do
  run_git_sync "$pair" install || die "could not download or mirror ${pair%%=*} from ${pair#*=}. Check your network, then run this again."
done

# Stop this factory's sync jobs for plugins that are no longer in SKILL_PLUGINS. Their mirrored
# folders and the plugins themselves stay. Only labels made like run_sync's are touched.
job_prefix="$LAUNCHD_LABEL_PREFIX.orca-skill-sync."
for plist in "$HOME/Library/LaunchAgents/$job_prefix"*.plist; do
  [[ -e "$plist" ]] || continue
  label="$(basename "$plist" .plist)"
  job_plugin="${label#"$job_prefix"}"
  wanted=0
  for entry in "${plugins[@]}"; do
    [[ "${entry%@*}" == "$job_plugin" ]] && wanted=1
  done
  for pair in ${git_sources[@]+"${git_sources[@]}"}; do
    [[ "${pair%%=*}" == "$job_plugin" ]] && wanted=1
  done
  if (( wanted == 0 )); then
    # A git source's job carries its URL (read before the job, and its plist, are removed).
    is_git_job=0
    grep -q '<key>GIT_SOURCE</key><string>[^<]' "$plist" && is_git_job=1
    LABEL="$label" "$BIN_DIR/orca-skill-sync.sh" uninstall
    if (( is_git_job )); then
      say "stopped the sync job of $job_plugin, which is no longer in SKILL_GIT_SOURCES (its mirrored skills and its download were left in place)"
      say "  to remove them: rm -rf \"$ORCA_SKILLS_DIR/$job_plugin\" \"$HOME/.cache/orca-skill-sync/$job_plugin\""
    else
      say "stopped the sync job of $job_plugin, which is no longer in SKILL_PLUGINS (its mirrored skills and the plugin were left in place)"
      say "  to remove them: rm -rf \"$ORCA_SKILLS_DIR/$job_plugin\"   and   claude plugin uninstall $job_plugin --scope user"
    fi
  fi
done

# ── MCP servers, registered per bot through Orca ─────────────────────
# BOT_MCP_SERVERS has one bot|name|command per line. The command may contain ${STITCH_API_KEY}: such a
# line is registered only when a key is set, and the key is filled in only for the call to Orca. What
# is printed always shows the placeholder, never the key. Orca lists each registered tool with the
# command it runs, so a server whose command differs from the configured one is replaced.
orca_cli="${ORCA_CLI_COMMAND:-orca}"
# shellcheck disable=SC2016  # the literal text ${STITCH_API_KEY} is what config.env contains
key_token='${STITCH_API_KEY}'

mcp_manual_command() {  # bot name command: the command to run by hand, key left as a placeholder
  local shown="${3//"$key_token"/<your Stitch API key>}"
  printf "  orca bot tools add '%s' --name %s --bot %s\n" "$shown" "$2" "$1"
}

# JSON from Orca -> one line per bot name, or per own tool as "name<TAB>command".
# Usage: json_names bots|own
json_names() {
  perl -MJSON::PP -e '
    local $/; my $d = eval { decode_json(<STDIN>) } or exit 0;
    my $r = $d->{result} or exit 0;
    if ($ARGV[0] eq "bots") { print "$_->{name}\n" for @{ $r->{bots} || [] }; exit 0 }
    for my $x (@{ $r->{own} || [] }) { print "$x->{name}\t", (defined $x->{detail} ? $x->{detail} : ""), "\n" }
  ' "$1"
}

register_mcp_servers() {
  local line bot name cmd real known_bots own out verb missing=""
  local entries=()
  while IFS= read -r line; do
    [[ -z "${line//[[:space:]]/}" || "$line" == \#* ]] && continue
    [[ "$line" == *"|"*"|"* ]] || die "BOT_MCP_SERVERS line '$line' must be bot|name|command"
    entries+=("$line")
  done <<< "${BOT_MCP_SERVERS:-}"
  (( ${#entries[@]} > 0 )) || return 0

  echo
  if ! command -v "$orca_cli" >/dev/null 2>&1; then
    say "warning: Orca's command line ('$orca_cli') was not found, so the bots' MCP servers were not registered. Run these by hand (Orca installs the command from its settings):"
    for line in "${entries[@]}"; do
      IFS='|' read -r bot name cmd <<< "$line"
      mcp_manual_command "$bot" "$name" "$cmd"
    done
    return 0
  fi
  if ! known_bots="$("$orca_cli" bot list --json 2>/dev/null | json_names bots)" || [[ -z "$known_bots" ]]; then
    say "warning: could not reach Orca, so the bots' MCP servers were not registered. Start Orca and run this again, or run these by hand:"
    for line in "${entries[@]}"; do
      IFS='|' read -r bot name cmd <<< "$line"
      mcp_manual_command "$bot" "$name" "$cmd"
    done
    return 0
  fi

  for line in "${entries[@]}"; do
    IFS='|' read -r bot name cmd <<< "$line"
    if ! grep -qxF "$bot" <<< "$known_bots"; then
      case " $missing " in *" $bot "*) ;; *) missing="$missing $bot" ;; esac
      continue
    fi
    real="$cmd"
    if [[ "$cmd" == *"$key_token"* ]]; then
      if [[ -z "$stitch_key" ]]; then
        say "skipped $name for $bot: it needs STITCH_API_KEY, which is not set in config.env"
        continue
      fi
      real="${cmd//"$key_token"/$stitch_key}"
    fi
    own="$("$orca_cli" bot tools --bot "$bot" --json 2>/dev/null | json_names own)"
    if grep -q "^$name	" <<< "$own"; then
      if grep -qxF "$name	$real" <<< "$own"; then
        say "$name is already registered for $bot"
        continue
      fi
      if ! out="$("$orca_cli" bot tools rm "$name" --bot "$bot" 2>&1)"; then
        say "warning: could not replace $name for $bot: ${out//"$stitch_key"/***}"
        continue
      fi
      verb="updated"
    else
      verb="registered"
    fi
    if out="$("$orca_cli" bot tools add "$real" --name "$name" --bot "$bot" 2>&1)"; then
      say "$verb $name for $bot"
    else
      # Orca's message could echo the command, so hide the key before showing it.
      say "warning: could not register $name for $bot: ${out//"${stitch_key:-@@none@@}"/***}"
      say "  by hand:"
      mcp_manual_command "$bot" "$name" "$cmd"
    fi
  done
  for bot in $missing; do
    case " $missing_bots " in *" $bot "*) ;; *) missing_bots="$missing_bots $bot" ;; esac
  done
}
# ── Plugins for one bot only (BOT_PLUGINS) ───────────────────────────
# Orca starts a bot's Claude in the bot's own folder, so a plugin installed there with --scope local
# (which writes that folder's .claude/settings.local.json) loads for that bot and no other: its
# skills, hooks and MCP servers. The folder is found by the name in its bot.json, which can differ
# from the folder's name. Nothing of another bot or of your own Claude Code settings is changed.
bot_folder() {  # bot name -> its folder, or nothing
  perl -MJSON::PP -e '
    for my $f (glob "\Q$ENV{HOME}\E/.orca/bots/*/bot.json") {
      open my $h, "<", $f or next; local $/; my $d = eval { decode_json(<$h>) } or next;
      if (($d->{name} // "") eq $ARGV[0]) { $f =~ s{/bot\.json$}{}; print $f; last }
    }' "$1"
}

# claude_json file expression: prints what the expression finds in a JSON file of ~/.claude, or nothing.
claude_json() {
  local file="$HOME/.claude/$1"
  shift
  [[ -f "$file" ]] || return 0
  perl -MJSON::PP -e '
    my $code = shift; local $/; my $d = eval { decode_json(<STDIN>) } or exit 0;
    my $v = eval $code; print $v if defined $v;' "$@" < "$file"
}

# shellcheck disable=SC2016 # the single-quoted arguments are Perl
# Added to Claude Code (not only declared in your settings) and at the version your settings pin. A
# plugin can't be installed from a marketplace that was never added, and changing the pin alone
# doesn't move it: it has to be added again.
# shellcheck disable=SC2016
marketplace_current() {
  local pin
  [[ -n "$(M="$1" claude_json plugins/known_marketplaces.json '$d->{$ENV{M}} && 1')" ]] || return 1
  pin="$(M="$1" claude_json settings.json '$d->{extraKnownMarketplaces}{$ENV{M}}{source}{ref}')"
  [[ -z "$pin" || "$pin" == "$(M="$1" claude_json plugins/known_marketplaces.json '$d->{$ENV{M}}{source}{ref}')" ]]
}

# What a pinned marketplace is pinned to, or nothing.
# shellcheck disable=SC2016
marketplace_pin() {
  local ref
  ref="$(M="$1" claude_json settings.json '$d->{extraKnownMarketplaces}{$ENV{M}}{source}{ref}')"
  [[ -n "$ref" ]] || ref="$(M="$1" claude_json plugins/known_marketplaces.json '$d->{$ENV{M}}{source}{ref}')"
  printf '%s' "$ref"
}

# A folder as it can be pasted into a shell.
quoted() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

pin_note() {  # marketplace -> a sentence about its pin, or nothing
  local ref
  ref="$(marketplace_pin "$1")"
  [[ -z "$ref" ]] || printf ' Your Claude Code pins %s to %s: change that ref under extraKnownMarketplaces in ~/.claude/settings.json (it also applies to your own projects that use this marketplace), then run this again.' "$1" "$ref"
}

# shellcheck disable=SC2016
setup_bot_plugins() {
  local line bot entry min folder marketplace source_repo pin version hint
  if [[ -z "${BOT_PLUGINS+set}" ]]; then
    say "no BOT_PLUGINS line in config.env, so no bot got its own plugins (the Architect's cloud skills, hook and servers): copy that line from config.example.env, and add cloud-agent-skills to SKILL_MARKETPLACES"
  fi
  (( ${#bot_plugins[@]} > 0 )) || return 0
  echo
  for line in "${bot_plugins[@]}"; do
    IFS='|' read -r bot entry min <<< "$line"
    folder="$(bot_folder "$bot")"
    if [[ -z "$folder" ]]; then
      case " $missing_bots " in *" $bot "*) ;; *) missing_bots="$missing_bots $bot" ;; esac
      continue
    fi
    marketplace="${entry#*@}"
    if [[ "$(E="$entry" claude_json settings.json '$d->{enabledPlugins}{$ENV{E}} ? 1 : undef')" == 1 ]]; then
      say "warning: $entry is enabled for your user, so every bot loads it. To keep it to $bot: claude plugin disable $entry --scope user"
    fi
    if ! marketplace_current "$marketplace"; then
      source_repo="$(marketplace_source "$marketplace")"
      if [[ -n "$source_repo" ]]; then
        # Added at the version your settings pin, if they pin one: a different one would be refused.
        pin="$(marketplace_pin "$marketplace")"
        source_repo="$source_repo${pin:+#$pin}"
        say "adding marketplace $source_repo"
        claude_plugin marketplace add "$source_repo" </dev/null || say "note: 'claude plugin marketplace add $source_repo' failed; trying the install anyway"
      fi
    fi
    refresh_marketplace "$marketplace"
    # Installing what is already installed succeeds and changes nothing; only the update moves a version.
    if ! (cd "$folder" && claude_plugin install "$entry" --scope local </dev/null); then
      hint=""
      if [[ -z "$(marketplace_source "$marketplace")" ]]; then
        hint=" If '$marketplace' isn't a marketplace Claude Code already knows, add it to SKILL_MARKETPLACES in config.env as $marketplace=owner/repo, then run this again."
      fi
      say "warning: could not install $entry for $bot.$hint$(pin_note "$marketplace")"
      say "  by hand: cd $(quoted "$folder") && claude plugin install $entry --scope local"
      continue
    fi
    (cd "$folder" && claude_plugin update "$entry" --scope local </dev/null) \
      || say "warning: update failed for $entry of $bot. To try by hand: cd $(quoted "$folder") && claude plugin update $entry --scope local"
    version="$(E="$entry" D="$(cd "$folder" && pwd -P)" claude_json plugins/installed_plugins.json \
      '(map { $_->{version} } grep { $_->{scope} eq "local" && $_->{projectPath} eq $ENV{D} } @{ $d->{plugins}{$ENV{E}} || [] })[0]')"
    if [[ ! "$version" =~ ^([0-9]+)\. ]]; then
      say "warning: could not tell which version of $entry $bot has (${version:-none recorded}); it needs $min or newer"
    elif (( BASH_REMATCH[1] < min )); then
      say "warning: $bot has $entry $version, older than the version $min it needs.$(pin_note "$marketplace")"
    else
      say "$bot has $entry $version (a new chat loads it)"
    fi
  done
}
# ── Orca setup: projects, models, prompts ────────────────────────────
# What Orca's command line allows, for the bots that exist in Orca. Bots not created yet are skipped and
# named. Orca has no command to read a bot's model or to set its prompt, so:
#   - the model is set on every run (setting the same value again changes nothing),
#   - a prompt is not written into Orca. The script renders the prompts and compares each with the copy it
#     kept (the one you last confirmed pasting); a bot whose prompt differs is named, with the file to paste,
#     on every run until you run `install.sh --prompts-pasted`, which updates the kept copy.
missing_bots=""  # bots the steps below found missing in Orca, named once after both steps
bot_field() {  # file key: the value of a top-level "key: value" line of a bot.yaml, comment removed
  sed -n "s/^$2:[[:space:]]*\([^[:space:]#]*\).*/\1/p" "$1" | head -n 1
}

orca_setup() {
  local known projects dir folder yaml bot model_id out src kept prev_note missing="" changed="" pending=""
  local state="$prompt_state"
  local folders=()
  for entry in "${plugins[@]}"; do folders+=("$ORCA_SKILLS_DIR/${entry%@*}"); done
  for pair in ${git_sources[@]+"${git_sources[@]}"}; do folders+=("$ORCA_SKILLS_DIR/${pair%%=*}"); done

  echo
  if ! command -v "$orca_cli" >/dev/null 2>&1; then
    say "warning: Orca's command line ('$orca_cli') was not found, so Orca was not set up. By hand:"
    echo "  1. add each skill folder as a project: orca repo add --path <folder>   (${folders[*]})"
    echo "  2. set each bot's model: orca bot set --bot <name> --model <model_id from bots/<bot>/bot.yaml>"
    echo "  3. paste out/<bot>/SOUL.md into each bot (run ./scripts/render-souls.sh first)"
    return 0
  fi
  if ! known="$("$orca_cli" bot list --json 2>/dev/null | json_names bots)" || [[ -z "$known" ]]; then
    say "warning: could not reach Orca, so Orca was not set up. Start Orca and run this again."
    return 0
  fi

  # Projects: each mirrored skill folder, never their parent. One already added is left alone.
  projects="$("$orca_cli" repo list --json 2>/dev/null | perl -MJSON::PP -e 'local $/; my $d = eval { decode_json(<STDIN>) } or exit 0; print "$_->{path}\n" for @{ ($d->{result} || {})->{repos} || [] }')" || projects=""
  for folder in "${folders[@]}"; do
    [[ -d "$folder/.claude/skills" ]] || { say "skipped project $(basename "$folder"): $folder has no skills yet"; continue; }
    if grep -qxF "$folder" <<< "$projects"; then
      say "project $(basename "$folder") is already added"
    elif out="$("$orca_cli" repo add --path "$folder" --kind folder 2>&1)"; then
      say "added project $(basename "$folder")"
    else
      say "warning: could not add project $(basename "$folder"): $out"
      say "  by hand: orca repo add --path $folder"
    fi
  done

  # Prompts are rendered once for all bots; a failed render only skips the prompt step.
  local rendered=0 render_out
  if render_out="$("$root/scripts/render-souls.sh" 2>&1)"; then rendered=1
  else say "warning: ./scripts/render-souls.sh failed (check config.env), so prompts were not compared. Its last line: $(printf '%s\n' "$render_out" | tail -n 1)"; fi

  for yaml in "$root"/bots/*/bot.yaml; do
    dir="$(dirname "$yaml")"; src="$(basename "$dir")"
    bot="$(bot_field "$yaml" name)"
    [[ -n "$bot" ]] || continue
    if ! grep -qxF "$bot" <<< "$known"; then
      missing="$missing $bot"; continue
    fi
    model_id="$(bot_field "$yaml" model_id)"
    if [[ -n "$model_id" ]]; then
      if out="$("$orca_cli" bot set --bot "$bot" --model "$model_id" 2>&1)"; then
        say "set $bot's model to $model_id"
      else
        say "warning: could not set $bot's model: $out"
        say "  by hand: orca bot set --bot $bot --model $model_id"
      fi
    fi
    if (( rendered )) && [[ -f "$root/out/$src/SOUL.md" ]]; then
      kept="$state/$src.md"; prev_note=""
      if [[ -f "$kept" ]] && cmp -s "$kept" "$root/out/$src/SOUL.md"; then
        say "$bot's prompt is unchanged"
      else
        if [[ -f "$kept" ]]; then prev_note=" (the one you last confirmed is kept in $kept)"; fi
        changed="$changed $bot"
        pending="$pending$src: paste $root/out/$src/SOUL.md into $bot in Orca"$'\n'
        say "$bot's prompt changed: paste out/$src/SOUL.md into $bot in Orca$prev_note"
      fi
    fi
  done
  missing_bots="$missing"
  if (( rendered )); then
    if [[ -n "$changed" ]]; then
      mkdir -p "$state"
      printf '%s' "$pending" > "$state/prompts-to-paste.log"
      changed="${changed# }"
      say "prompts to paste: ${changed// /, }. Every run names them until you confirm: after pasting, run ./scripts/install.sh --prompts-pasted (the list is also in $state/prompts-to-paste.log)"
    else
      rm -f "$state/prompts-to-paste.log"
    fi
  fi
}
orca_setup
register_mcp_servers
setup_bot_plugins
if [[ -n "$missing_bots" ]]; then
  missing_bots="${missing_bots# }"
  say "bots not created in Orca yet: ${missing_bots// /, }. Create them, then run ./scripts/install.sh again to set their model, compare their prompt, register their MCP servers and install their plugins."
fi

# ── Next steps ───────────────────────────────────────────────────────
echo
say "done. Skill sources to link in Orca:"
for entry in "${plugins[@]}"; do
  echo "  $ORCA_SKILLS_DIR/${entry%@*}"
done
for pair in ${git_sources[@]+"${git_sources[@]}"}; do
  echo "  $ORCA_SKILLS_DIR/${pair%%=*}"
done
if (( stitch_key_set )); then
  say "STITCH_API_KEY is set in config.env (not shown)."
else
  say "STITCH_API_KEY is not set: the Designer will build HTML prototypes instead of Stitch screens."
fi
echo
echo "Next: create the bots in Orca (see README, step 5), run ./scripts/install.sh again (it sets their models and MCP servers and names the prompts that changed), then link each bot's skill folders."
