#!/usr/bin/env sh
# fond static checks for `./task gate`: manifest versions, Nim check, svelte-check
# and the prettier check. Needs the toolchains but installs nothing and never
# touches a database.
set -eu
cd "$(dirname "$0")/.."

# Before the toolchain guard on purpose: this one is plain text and it is the
# mistake that already shipped (a manifest left behind at an old version).
sh ops/scripts/version-check.sh || exit 1

if ! command -v nim >/dev/null 2>&1; then
  printf '   nim not on PATH: static checks skipped here (CI runs them)\n'
  exit 0
fi

sh ./task check
