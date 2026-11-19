#!/usr/bin/env sh
# fond test hook for `./task gate-full`: the backend offline suite and the web unit tests, then
# the build that proves both halves still compile. `gate` already ran the static checks.
set -eu
cd "$(dirname "$0")/.."

sh ./task test
sh ./task build
