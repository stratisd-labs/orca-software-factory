#!/usr/bin/env bash
# orca-worktree-setup: fast setup for a new Orca worktree of a JS/TS repo.
#
# Orca runs a repo's Setup Script when it creates a worktree, with
# ORCA_ROOT_PATH (the main checkout) and ORCA_WORKSPACE_NAME set.
#
# Instead of a fresh install in every worktree, this clones the main
# checkout's node_modules when the lockfile is identical. On macOS APFS
# the clone is copy-on-write (cp -c): near-instant and no extra disk.
# If the lockfile differs, or the main checkout has no node_modules,
# it falls back to an offline-first install with the repo's package manager.
#
# Also copies git-ignored local files the app needs (.env*) and the
# Angular build cache, so the first build in the worktree is warm.
#
# Point each repo's Setup Script in Orca at this file (or at a one-line
# shim in the repo: exec "$HOME/bin/orca-worktree-setup.sh" "$@").
#
# Keep the main checkout's dependencies current: the clone is only as
# fresh as what's installed there.

set -euo pipefail

start=$SECONDS
root="${ORCA_ROOT_PATH:?ORCA_ROOT_PATH not set: run this from an Orca Setup Script}"
wt="$(git rev-parse --show-toplevel)"
root="$(cd "$root" && pwd -P)"
wt="$(cd "$wt" && pwd -P)"

if [[ "$wt" == "$root" ]]; then
  echo "orca-worktree-setup: running in the main checkout, nothing to do" >&2
  exit 0
fi

log() { echo "orca-worktree-setup: $*"; }

# Copy-on-write clone where the filesystem supports it.
clone() {
  if [[ "$(uname)" == "Darwin" ]]; then
    cp -c -R "$1" "$2" 2>/dev/null || cp -R "$1" "$2"
  else
    cp -R --reflink=auto "$1" "$2"
  fi
}

# 1. Dependencies
lockfile=""
for f in pnpm-lock.yaml package-lock.json yarn.lock bun.lock bun.lockb; do
  [[ -f "$wt/$f" ]] && { lockfile="$f"; break; }
done

if [[ -z "$lockfile" ]]; then
  log "no lockfile, skipping dependencies"
elif [[ -d "$root/node_modules" ]] && cmp -s "$root/$lockfile" "$wt/$lockfile"; then
  # Same lockfile: clone every top-level node_modules (covers workspaces).
  count=0
  while IFS= read -r -d '' dir; do
    rel="${dir#"$root"/}"
    [[ -e "$wt/$rel" ]] && continue
    mkdir -p "$(dirname "$wt/$rel")"
    clone "$dir" "$wt/$rel"
    count=$((count + 1))
  done < <(find "$root" -name node_modules -type d -prune -not -path '*/.git/*' -print0)
  log "cloned $count node_modules folder(s) from the main checkout ($lockfile unchanged)"
else
  log "$lockfile differs from the main checkout or it has no node_modules: installing"
  cd "$wt"
  case "$lockfile" in
    pnpm-lock.yaml) pnpm install --frozen-lockfile --prefer-offline ;;
    package-lock.json) npm ci --prefer-offline --no-audit --no-fund ;;
    yarn.lock) yarn install --frozen-lockfile --prefer-offline ;;
    bun.lock|bun.lockb) bun install --frozen-lockfile ;;
  esac
fi

# 2. Git-ignored local files and build caches from the main checkout
copied=0
while IFS= read -r -d '' f; do
  rel="${f#"$root"/}"
  [[ -e "$wt/$rel" ]] && continue
  mkdir -p "$(dirname "$wt/$rel")"
  clone "$f" "$wt/$rel"
  copied=$((copied + 1))
done < <(find "$root" \( -name node_modules -o -name .git \) -prune -o \
  \( -name '.env' -o -name '.env.*' -o -name '.mcp.json' \) -type f -print0 \
  -o -name .angular -type d -prune -print0)
log "copied $copied local file(s) and cache folder(s)"

log "done in $((SECONDS - start))s"
