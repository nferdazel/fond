#!/usr/bin/env sh
# fond test hook for `./task gate-full`: the backend offline suite and the web unit tests, then
# the build that proves both halves still compile. `gate` already ran the static checks.
#
# The deploy-hook test goes here too: it stubs podman/systemctl/cosign behind PATH, starts its
# own listeners and never touches qouver1, so it needs nothing a laptop does not have. It was
# red for weeks because no gate named it.
set -eu
cd "$(dirname "$0")/.."

sh ./task test
sh ./task build

if command -v python3 >/dev/null 2>&1; then
  printf '\n== deploy hook (ops/tests/test_deploy_hook.py)\n'
  python3 ops/tests/test_deploy_hook.py
else
  printf '\n-- SKIP: deploy hook test (python3 not on PATH)\n'
fi
