#!/usr/bin/env bash
# render-souls: fill the {{...}} placeholders in bots/*/SOUL.md from config.env
# and write the results to out/<bot>/SOUL.md, ready to paste into Orca.
#
# Usage:
#   ./scripts/render-souls.sh               # render every bot
#   ./scripts/render-souls.sh --copy coder  # render, then copy one bot's prompt to the clipboard
#
# Placeholders it derives from config.env:
#   {{GITHUB_IDENTITY}}           which account every bot but the Reviewer acts as
#   {{GITHUB_REVIEWER_IDENTITY}}  which account the Reviewer acts as
#   {{BIN_DIR}}                   BIN_DIR, where install.sh puts the scripts (default $HOME/bin)
#   {{DESIGN_BACKEND_ORDER}}      the Designer's backends in order, from DESIGN_BACKENDS
#   {{SHARED_SKILL_REPO_LIST}}    the Architect's shared skill repos, from SHARED_SKILL_REPOS
# Any other {{NAME}} is filled from a config.env variable of the same name.
# A placeholder left unfilled stops the script.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$root/config.env"
out="$root/out"

die() { echo "render-souls: $*" >&2; exit 1; }

copy_bot=""
case "${1:-}" in
  "") ;;
  --copy) copy_bot="${2:?usage: render-souls.sh --copy <bot>}" ;;
  -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) die "unknown option '$1' (try --help)" ;;
esac

[[ -f "$config" ]] || die "no config.env. Run: cp config.example.env config.env, then fill it in."
export USER="${USER:-$(id -un)}"  # config.env uses $USER
set -a
# shellcheck source=/dev/null
source "$config"
set +a

# ── Validate the GitHub settings ─────────────────────────────────────
[[ -n "${GITHUB_DEFAULT_ACCOUNT:-}" && "$GITHUB_DEFAULT_ACCOUNT" != "your-github-user" ]] \
  || die "set GITHUB_DEFAULT_ACCOUNT in config.env"
[[ -n "${GITHUB_REVIEWER_ACCOUNT:-}" && "$GITHUB_REVIEWER_ACCOUNT" != "your-github-user-reviewer" ]] \
  || die "set GITHUB_REVIEWER_ACCOUNT in config.env"
if [[ "$GITHUB_REVIEWER_ACCOUNT" == "$GITHUB_DEFAULT_ACCOUNT" ]]; then
  echo "render-souls: warning: the Reviewer uses the same account as the Coder; it won't be able to approve the Coder's PRs" >&2
fi

alt="${GITHUB_ALT_ACCOUNT:-}"
read -r -a owners <<< "${GITHUB_ALT_OWNERS:-}"
if [[ -n "$alt" && ${#owners[@]} -eq 0 ]]; then
  die "GITHUB_ALT_ACCOUNT is set but GITHUB_ALT_OWNERS is empty"
fi
if [[ -z "$alt" && ${#owners[@]} -gt 0 ]]; then
  die "GITHUB_ALT_OWNERS is set but GITHUB_ALT_ACCOUNT is empty"
fi

# "a", "a or b", "a, b or c"
join_or() {
  local n=$#
  if (( n == 1 )); then printf '%s' "$1"; return; fi
  local i=0 s=""
  for x in "$@"; do
    i=$((i + 1))
    if (( i == 1 )); then s="$x"
    elif (( i == n )); then s="$s or $x"
    else s="$s, $x"
    fi
  done
  printf '%s' "$s"
}

identity() {
  local account="$1"
  if [[ -n "$alt" ]]; then
    printf 'act as @%s by default, and as @%s in repos owned by %s.' \
      "$account" "$alt" "$(join_or "${owners[@]}")"
  else
    printf 'act as @%s.' "$account"
  fi
}

GITHUB_IDENTITY="$(identity "$GITHUB_DEFAULT_ACCOUNT")"
GITHUB_REVIEWER_IDENTITY="$(identity "$GITHUB_REVIEWER_ACCOUNT")"
export GITHUB_IDENTITY GITHUB_REVIEWER_IDENTITY

export BIN_DIR="${BIN_DIR:-$HOME/bin}"  # the same default as install.sh

# ── Design backends (the Designer's order) ───────────────────────────
# DESIGN_BACKENDS is optional: a config.env from before it existed gets the default.
# The prototype is always the last fallback, so it is added when left out.
backends=()
set -f  # no file-name expansion of the words below (a value like * is an error, not a file list)
for b in ${DESIGN_BACKENDS:-stitch claude-design prototype}; do
  case "$b" in
    stitch|claude-design|prototype) ;;
    *) die "DESIGN_BACKENDS: unknown backend '$b' (allowed: stitch, claude-design, prototype)" ;;
  esac
  for seen in ${backends[@]+"${backends[@]}"}; do
    [[ "$seen" != "$b" ]] || die "DESIGN_BACKENDS: '$b' is listed twice"
  done
  backends+=("$b")
done
set +f
has_prototype=0
for b in "${backends[@]}"; do if [[ "$b" == prototype ]]; then has_prototype=1; fi; done
if (( has_prototype == 0 )); then backends+=(prototype); fi
[[ "${backends[${#backends[@]}-1]}" == prototype ]] || die "DESIGN_BACKENDS: 'prototype' must be last, it is the fallback that always works"
DESIGN_BACKEND_ORDER=""
for b in "${backends[@]}"; do
  if [[ -z "$DESIGN_BACKEND_ORDER" ]]; then DESIGN_BACKEND_ORDER="\`$b\`"; else DESIGN_BACKEND_ORDER="$DESIGN_BACKEND_ORDER, then \`$b\`"; fi
done
export DESIGN_BACKEND_ORDER

# ── Shared skill repos (the Architect) ───────────────────────────────
# SHARED_SKILL_REPOS is optional, one owner/repo|what it is for per line. Empty or missing means none.
SHARED_SKILL_REPO_LIST=""
while read -r line; do
  line="${line%$'\r'}"
  [[ -n "$line" ]] || continue
  read -r repo <<< "${line%%|*}"
  purpose=""
  if [[ "$line" == *"|"* ]]; then read -r purpose <<< "${line#*|}"; fi
  [[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ && -n "$purpose" ]] \
    || die "SHARED_SKILL_REPOS: '$line' is not owner/repo|what it is for"
  SHARED_SKILL_REPO_LIST+="${SHARED_SKILL_REPO_LIST:+$'\n'}- $repo: $purpose"
done <<< "${SHARED_SKILL_REPOS:-}"
export SHARED_SKILL_REPO_LIST="${SHARED_SKILL_REPO_LIST:-- None is configured.}"

# ── Render ───────────────────────────────────────────────────────────
shopt -s nullglob
souls=("$root"/bots/*/SOUL.md)
(( ${#souls[@]} > 0 )) || die "no bots/*/SOUL.md found"

for soul in "${souls[@]}"; do
  bot="$(basename "$(dirname "$soul")")"
  mkdir -p "$out/$bot"
  perl -pe 's/\{\{(\w+)\}\}/exists $ENV{$1} ? $ENV{$1} : "{{$1}}"/ge' "$soul" > "$out/$bot/SOUL.md"
  if left="$(grep -o '{{[A-Za-z0-9_]*}}' "$out/$bot/SOUL.md" | sort -u | tr '\n' ' ')" && [[ -n "$left" ]]; then
    die "$bot: no value for $left(add it to config.env)"
  fi
  echo "render-souls: $bot -> out/$bot/SOUL.md"
done

if [[ -n "$copy_bot" ]]; then
  file="$out/$copy_bot/SOUL.md"
  [[ -f "$file" ]] || die "no bot named '$copy_bot'"
  command -v pbcopy >/dev/null || die "pbcopy not found (macOS only); open $file instead"
  pbcopy < "$file"
  echo "render-souls: copied $copy_bot's prompt to the clipboard"
fi
