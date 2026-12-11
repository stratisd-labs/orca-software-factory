#!/bin/zsh
# orca-skill-sync: mirror a Claude Code plugin's skills into a folder that
# Orca bots can use as a skill source.
#
# Why: Orca runs each bot's Claude with its own config dir, so bots never see
# your global ~/.claude plugins. A bot only gets skills from .claude/skills (or
# .agents/skills) of the projects linked as its skill sources, and Orca ignores
# symlinks that point outside that project. This script copies the plugin's
# skills (real files, flattened) into one such project and keeps it current.
#
# Usage:
#   ./orca-skill-sync.sh            # sync once
#   ./orca-skill-sync.sh install    # sync now + every INTERVAL seconds (launchd)
#   ./orca-skill-sync.sh uninstall  # remove the launchd job
#
# Override any setting with an env var, e.g.:
#   PLUGIN=my-plugin MARKETPLACE=my-marketplace ./orca-skill-sync.sh install
#
# Skills that are not a Claude Code plugin (Stitch's, for example) come from a public git
# repository instead: set GIT_SOURCE to its https URL. The script keeps a shallow clone
# in $GIT_CACHE/$PLUGIN (default ~/.cache/orca-skill-sync), updates it on every run, and
# mirrors the skills of its newest commit. If the update fails it keeps the clone it has.
#   PLUGIN=stitch-skills GIT_SOURCE=https://github.com/google-labs-code/stitch-skills ./orca-skill-sync.sh install
#
# Then in Orca: link $DEST as a skill source for each bot.

set -euo pipefail
setopt null_glob extended_glob

PLUGIN="${PLUGIN:-mattpocock-skills}"
MARKETPLACE="${MARKETPLACE:-claude-plugins-official}"
DEST="${DEST:-$HOME/orca-skills/$PLUGIN}"
LABEL="${LABEL:-com.${USER}.orca-skill-sync.${PLUGIN}}"
INTERVAL="${INTERVAL:-3600}"
GIT_SOURCE="${GIT_SOURCE:-}"
GIT_CACHE="${GIT_CACHE:-$HOME/.cache/orca-skill-sync}"

CACHE="$HOME/.claude/plugins/cache/$MARKETPLACE/$PLUGIN"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SELF="${0:A}"

# Bring the shallow clone of GIT_SOURCE up to date. Sets $latest (the folder to mirror) and $version.
fetch_git_source() {
  local clone="$GIT_CACHE/$PLUGIN"
  if [[ -d "$clone/.git" ]]; then
    git -C "$clone" fetch -q --depth 1 origin 2>/dev/null \
      && git -C "$clone" reset -q --hard FETCH_HEAD \
      || echo "orca-skill-sync: could not update $GIT_SOURCE; keeping what is already downloaded" >&2
  else
    mkdir -p "$GIT_CACHE"
    rm -rf "$clone"
    if ! git clone -q --depth 1 "$GIT_SOURCE" "$clone"; then
      rm -rf "$clone"
      echo "orca-skill-sync: could not download $GIT_SOURCE" >&2
      exit 1
    fi
  fi
  latest="$clone"
  version="$(git -C "$clone" rev-parse --short HEAD)"
}

sync() {
  local latest version
  if [[ -n "$GIT_SOURCE" ]]; then
    fetch_git_source
  else
    # Newest installed version (numeric sort, so 1.10.0 > 1.9.0).
    local versions=( "$CACHE"/*(/n) )
    if (( ${#versions} == 0 )); then
      echo "orca-skill-sync: no installed versions under $CACHE" >&2
      exit 1
    fi
    latest="${versions[-1]}"
    version="${latest:t}"
  fi

  local skills="$DEST/.claude/skills"
  local tmp="$skills.tmp"
  rm -rf "$tmp"
  mkdir -p "$tmp"

  # Find every skill at any depth and flatten it to .claude/skills/<name>.
  local f dir name count=0
  for f in "$latest"/**/SKILL.md; do
    dir="${f:h}"
    name="${dir:t}"
    if [[ -e "$tmp/$name" ]]; then
      echo "orca-skill-sync: duplicate skill name '$name', keeping the first" >&2
      continue
    fi
    cp -R "$dir" "$tmp/$name"
    (( count += 1 ))
  done

  rm -rf "$skills"
  mv "$tmp" "$skills"
  [[ -d "$DEST/.git" ]] || git -C "$DEST" init -q
  printf '%s\n' "$version" > "$DEST/.plugin-version"
  echo "orca-skill-sync: $count skills from $PLUGIN $version -> $skills"
}

install() {
  sync
  mkdir -p "${PLIST:h}"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>/bin/zsh</string><string>$SELF</string><string>sync</string>
  </array>
  <key>EnvironmentVariables</key><dict>
    <key>PLUGIN</key><string>$PLUGIN</string>
    <key>MARKETPLACE</key><string>$MARKETPLACE</string>
    <key>DEST</key><string>$DEST</string>
    <key>GIT_SOURCE</key><string>$GIT_SOURCE</string>
    <key>GIT_CACHE</key><string>$GIT_CACHE</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>$INTERVAL</integer>
  <key>StandardErrorPath</key><string>/tmp/$LABEL.log</string>
</dict></plist>
EOF
  launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$UID" "$PLIST"
  echo "orca-skill-sync: launchd job $LABEL runs every ${INTERVAL}s"
}

uninstall() {
  launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "orca-skill-sync: removed $LABEL (synced files left in $DEST)"
}

case "${1:-sync}" in
  sync) sync ;;
  install) install ;;
  uninstall) uninstall ;;
  *) echo "usage: ${0:t} [sync|install|uninstall]" >&2; exit 2 ;;
esac
