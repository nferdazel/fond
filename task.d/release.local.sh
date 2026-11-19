#!/usr/bin/env sh
# fond release hook: stamps the new version into the web package.json.
# Called by task.d/release.sh as: sh task.d/release.local.sh <new> <old>
set -eu
cd "$(dirname "$0")/.."

new=$1

for f in package.json apps/web/package.json; do
  [ -f "$f" ] || continue
  sed -i.bak -E "0,/\"version\": *\"[^\"]*\"/s//\"version\": \"$new\"/" "$f"
  rm -f "$f.bak"
  git add "$f"
done
