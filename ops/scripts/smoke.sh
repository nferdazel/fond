#!/usr/bin/env bash
# Post-deploy smoke: one endpoint, one status code. Defaults to `/q/health/ready`,
# which runs `SELECT 1` — `/q/health/live` is a static string and answers 200 for a
# container that has lost its database. Pass a URL to check another surface.
set -euo pipefail

ENDPOINT="${1:-http://127.0.0.1:8099/q/health/ready}"

echo "Checking health endpoint: $ENDPOINT..."
STATUS=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$ENDPOINT")

if [ "$STATUS" = "200" ]; then
  echo "OK: Service returned 200"
  exit 0
else
  echo "ERROR: Service returned status $STATUS"
  exit 1
fi
