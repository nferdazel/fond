#!/usr/bin/env sh
# fond static checks for `./task gate`: Nim check, svelte-check and the prettier check.
# Needs the toolchains but installs nothing and never touches a database.
set -eu
cd "$(dirname "$0")/.."

if ! command -v nim >/dev/null 2>&1; then
  printf '   nim not on PATH: static checks skipped here (CI runs them)\n'
  exit 0
fi

sh ./task check
