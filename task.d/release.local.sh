#!/usr/bin/env sh
# fond release hook: stamps the new version into the web package.json.
# Called by task.d/release.sh as: sh task.d/release.local.sh <new> <old>
#
# The version line is replaced with a plain `s///`, not `sed 0,/re/`: that address
# is a GNU extension, and BSD sed on macOS accepted it and substituted nothing
# (exit 0), so a release could tag with VERSION bumped and the manifest stale.
# A file that is still not stamped fails the hook instead of passing silently.
set -eu
cd "$(dirname "$0")/.."

new=$1

for f in package.json apps/web/package.json; do
  [ -f "$f" ] || continue
  if ! grep -q '"version"[[:space:]]*:' "$f"; then
    printf 'release hook: %s declares no version, not stamped\n' "$f"
    continue
  fi
  sed -i.bak -E "s/\"version\"[[:space:]]*:[[:space:]]*\"[^\"]*\"/\"version\": \"$new\"/" "$f"
  rm -f "$f.bak"
  if ! grep -q "\"version\"[[:space:]]*:[[:space:]]*\"$new\"" "$f"; then
    printf 'release hook: %s was not stamped with %s\n' "$f" "$new" >&2
    exit 1
  fi
  printf 'release hook: %s -> %s\n' "$f" "$new"
  git add "$f"
done
