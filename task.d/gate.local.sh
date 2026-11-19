#!/usr/bin/env sh
# fond static checks for `./task gate`: Nim check, svelte-check and the prettier check.
# Needs the toolchains but installs nothing and never touches a database.
set -eu
cd "$(dirname "$0")/.."

sh ./task check
