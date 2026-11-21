#!/usr/bin/env sh
# fond test hook for `./task gate-full`: the backend offline suite and the web unit tests, then
# the build that proves both halves still compile. `gate` already ran the static checks.
#
# CI runs three more suites that this hook never did — the database integration files
# (`test:api --all`), the golden contract (`diff --fresh`) and the user journeys
# (`test:e2e`) — so a local release gate could be green while the push turned red.
# They need a reachable Postgres; a machine without one says so instead of passing a
# weaker gate.
#
# The deploy-hook test goes here too: it stubs podman/systemctl/cosign behind PATH, starts its
# own listeners and never touches qouver1, so it needs nothing a laptop does not have. It was
# red for weeks because no gate named it.
set -eu
cd "$(dirname "$0")/.."

sh ./task test
sh ./task build

if sh ./task db:probe; then
  sh ./task test:api --all
  sh ./task diff --fresh
  sh ./task test:e2e
else
  printf '\n-- SKIP: database integration, golden contract and e2e (no reachable Postgres)\n'
  printf '   CI runs all three; export DB_HOST/DB_PORT/DB_USER/DB_PASSWORD or FOND_TEST_PSQL to run them here.\n'
fi

if command -v python3 >/dev/null 2>&1; then
  printf '\n== deploy hook (ops/tests/test_deploy_hook.py)\n'
  python3 ops/tests/test_deploy_hook.py
else
  printf '\n-- SKIP: deploy hook test (python3 not on PATH)\n'
fi
