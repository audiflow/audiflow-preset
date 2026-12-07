#!/usr/bin/env bash
# Bump dataVersions in an exported dev tree so dev apps refetch what changed.
#
# Args:
#   $1  dev tag the tree was exported from
#   $2  exported presets/ directory to rewrite in place
#
# Env:
#   MAIN_REF      ref the tag branched from (default: origin/main)
#   DEV_LIVE_URL  base URL of the live dev tree for this major, e.g.
#                 https://audiflow.github.io/audiflow-preset/assets-dev/v8
#                 (optional; when unset or unreachable, live versions count as 0)
#
# Dev tags sit on unmerged branch commits, which still carry main's versions,
# and the app skips a preset whose dataVersion equals its cached one. Every
# preset changed since the merge-base therefore goes one past the highest
# version among the tag, main and the live dev site; the root meta follows.
# Must run inside the source repo.
set -eu

HERE="$(CDPATH= cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/lib.sh"

TAG="${1:?dev tag required}"
TREE="${2:?exported presets directory required}"
MAIN_REF="${MAIN_REF:-origin/main}"
DEV_LIVE_URL="${DEV_LIVE_URL:-}"

require_cmd git
require_cmd jq
require_cmd curl

[ -f "$TREE/meta.json" ] || { echo "bump-dev-tree: $TREE/meta.json missing" >&2; exit 1; }

base="$(git merge-base "$MAIN_REF" "$TAG")" || {
  echo "bump-dev-tree: no merge-base between $MAIN_REF and $TAG" >&2
  exit 1
}

# Version of a meta file at a ref; 0 when absent.
version_at_ref() {
  git show "$1:presets/$2" 2>/dev/null | jq -r '.dataVersion // 0' 2>/dev/null || echo 0
}

# Version the live dev site serves; 0 when unset or unreachable. A miss only
# risks one skipped refetch, so it must not fail the deploy.
version_live() {
  [ -n "$DEV_LIVE_URL" ] || { echo 0; return; }
  local body
  if ! body="$(curl -fsS --max-time 10 "$DEV_LIVE_URL/$1" 2>/dev/null)"; then
    echo "::warning::bump-dev-tree: could not read $DEV_LIVE_URL/$1" >&2
    echo 0
    return
  fi
  printf '%s' "$body" | jq -r '.dataVersion // 0' 2>/dev/null || echo 0
}

next_version() { # meta path relative to presets/
  local tree_v main_v live_v
  tree_v="$(jq -r '.dataVersion // 0' "$TREE/$1")"
  main_v="$(version_at_ref "$MAIN_REF" "$1")"
  live_v="$(version_live "$1")"
  printf '%s\n' "$tree_v" "$main_v" "$live_v" | sort -n | tail -1 | awk '{print $1 + 1}'
}

set_version() { # file version
  local tmp
  tmp="$(mktemp)"
  jq --argjson v "$2" '.dataVersion = $v' "$1" >"$tmp"
  mv "$tmp" "$1"
}

changed_ids="$(git diff --name-only "$base" "$TAG" -- presets/ |
  sed -n 's#^presets/\([^/]*\)/.*#\1#p' | sort -u)"

if [ -z "$changed_ids" ]; then
  echo "bump-dev-tree: $TAG has no preset changes against $MAIN_REF"
  exit 0
fi

for id in $changed_ids; do
  meta="$id/meta.json"
  [ -f "$TREE/$meta" ] || continue
  v="$(next_version "$meta")"
  set_version "$TREE/$meta" "$v"
  tmp="$(mktemp)"
  jq --arg id "$id" --argjson v "$v" \
    '.presets |= map(if .id == $id then .dataVersion = $v else . end)' \
    "$TREE/meta.json" >"$tmp"
  mv "$tmp" "$TREE/meta.json"
  echo "bump-dev-tree: $id -> $v"
done

root_v="$(next_version meta.json)"
set_version "$TREE/meta.json" "$root_v"
echo "bump-dev-tree: root -> $root_v"
