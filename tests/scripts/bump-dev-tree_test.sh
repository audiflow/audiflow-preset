#!/usr/bin/env bash
# bump-dev-tree.sh against a fixture repo, with a local directory standing in
# for the live dev site.
set -u
HERE="$(CDPATH= cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH= cd -P -- "$HERE/../.." && pwd)"
. "$HERE/_assert.sh"

S="$ROOT/scripts/ci/bump-dev-tree.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

git init -q -b main "$TMP/repo"
cd "$TMP/repo"
git config user.email t@t.t
git config user.name tester

write_meta() { # id version
  mkdir -p "presets/$1"
  printf '{"id": "%s", "dataVersion": %s}\n' "$1" "$2" >"presets/$1/meta.json"
}
write_root() { # root a b
  cat >presets/meta.json <<EOF
{"schemaVersion": 8, "dataVersion": $1, "presets": [
  {"id": "a", "dataVersion": $2}, {"id": "b", "dataVersion": $3}]}
EOF
}

write_meta a 5; write_meta b 3; write_root 12 5 3
mkdir -p presets/a/playlists; echo '{"v":0}' >presets/a/playlists/x.json
git add presets; git commit -qm init
git tag dev/v8.12

git switch -qc feat
echo '{"v":1}' >presets/a/playlists/x.json
git commit -qam "change a"
git tag dev/v8.13

# Fresh export of a tag's presets/, like build-pages-tree.sh produces.
export_tag() { rm -rf "$TMP/out"; mkdir -p "$TMP/out"; git archive "$1" presets | tar -x -C "$TMP/out"; }
version() { jq -r .dataVersion "$TMP/out/presets/$1"; }
entry() { jq -r --arg id "$1" '.presets[] | select(.id == $id) | .dataVersion' "$TMP/out/presets/meta.json"; }
run() { MAIN_REF=main bash "$S" "$1" "$TMP/out/presets"; }

# Changed preset goes one past the highest known version; others stay.
export_tag dev/v8.13
run dev/v8.13 >/dev/null 2>&1
assert_exit "rc" "0" "$?"
assert_eq "changed preset bumped" "6" "$(version a/meta.json)"
assert_eq "root entry follows" "6" "$(entry a)"
assert_eq "untouched preset kept" "3" "$(version b/meta.json)"
assert_eq "untouched entry kept" "3" "$(entry b)"
assert_eq "root dataVersion bumped" "13" "$(version meta.json)"

# The live dev site already serves a higher version: go past it, so a dev app
# that cached the previous dev publish sees a different version and refetches.
mkdir -p "$TMP/live/a"
echo '{"dataVersion": 9}' >"$TMP/live/a/meta.json"
echo '{"dataVersion": 20}' >"$TMP/live/meta.json"
export_tag dev/v8.13
DEV_LIVE_URL="file://$TMP/live" run dev/v8.13 >/dev/null 2>&1
assert_eq "past live version" "10" "$(version a/meta.json)"
assert_eq "root past live" "21" "$(version meta.json)"

# main moved ahead (another PR changed a and was bumped): go past main.
git switch -q main
write_meta a 7; write_root 14 7 3; git commit -qam "bump on main"
git switch -q feat
export_tag dev/v8.13
run dev/v8.13 >/dev/null 2>&1
assert_eq "past main version" "8" "$(version a/meta.json)"
assert_eq "root past main" "15" "$(version meta.json)"

# A tag with no preset changes against main leaves the tree untouched.
export_tag dev/v8.12
before="$(cd "$TMP/out" && find presets -type f -exec cat {} + | shasum)"
run dev/v8.12 >/dev/null 2>&1
assert_exit "no-change rc" "0" "$?"
after="$(cd "$TMP/out" && find presets -type f -exec cat {} + | shasum)"
assert_eq "no-change tree untouched" "$before" "$after"

# An unreachable live site degrades to tag/main versions instead of failing.
export_tag dev/v8.13
DEV_LIVE_URL="file://$TMP/missing" run dev/v8.13 >/dev/null 2>&1
assert_exit "unreachable live rc" "0" "$?"
assert_eq "unreachable live falls back" "8" "$(version a/meta.json)"

summary
