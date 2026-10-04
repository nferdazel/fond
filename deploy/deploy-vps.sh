#!/usr/bin/env bash
# Deploy fond.
#
# Pembagian tanggung jawab (penting):
#   - WEB  : dibangun & dideploy OLEH SCRIPT INI (terpicu webhook GitHub saat push;
#            VPS punya Node, build web ringan).
#   - API  : dibangun di CI (Java native terlalu berat untuk VPS 2 vCPU) dan
#            di-roll OLEH JOB `deploy-api` di GitHub Actions SETELAH image ter-push.
#            Script ini TIDAK menyentuh fond-api.
#
# Kontrak tetap: ref-guard fail-closed, fetch+reset.
set -euo pipefail

REPO="${1:-fond}"
REF="${2:-}"
LOG="/srv/qouver/apps/fond/logs/deploy.log"
APP_DIR="/srv/qouver/apps/fond"
mkdir -p "$APP_DIR/logs"
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

log "Deploy trigger received for: $REPO ref=$REF"

# Fail-closed: hanya deploy untuk push ke branch main
if [ -n "$REF" ] && [ "$REF" != "refs/heads/main" ]; then
  log "==> skip: ref=$REF (bukan main)"
  exit 0
fi

: "${FOND_GIT_URL:?FOND_GIT_URL belum di-set}"

MONO_DIR="$APP_DIR/monorepo"
IS_FIRST=0

if [ -d "$MONO_DIR/.git" ]; then
  cd "$MONO_DIR"
  OLD_REV=$(git rev-parse HEAD 2>/dev/null || echo "")
  git fetch origin main && git reset --hard origin/main 2>&1 | tee -a "$LOG"
  NEW_REV=$(git rev-parse HEAD 2>/dev/null || echo "")
  if [ "$OLD_REV" != "$NEW_REV" ] && [ -n "$OLD_REV" ]; then
    CHANGED_FILES=$(git diff --name-only "$OLD_REV" "$NEW_REV" 2>/dev/null || echo "web/")
  else
    CHANGED_FILES="web/"
  fi
else
  log "Cloning fond -> $MONO_DIR"
  git clone "$FOND_GIT_URL" "$MONO_DIR" 2>&1 | tee -a "$LOG"
  CHANGED_FILES="web/"
  IS_FIRST=1
fi

# ── Web (statis) ──
if echo "$CHANGED_FILES" | grep -q "^web/" || [ "$IS_FIRST" -eq 1 ]; then
  log "==> Build web (static)..."
  cd "$MONO_DIR/web"
  npm install --no-audit --no-fund 2>&1 | tail -5 | tee -a "$LOG"
  npm run build 2>&1 | tail -10 | tee -a "$LOG"

  if [ -d "$MONO_DIR/web/build" ]; then
    WEB_NEW="$APP_DIR/web.new"
    rm -rf "$WEB_NEW"
    cp -a "$MONO_DIR/web/build" "$WEB_NEW"
    rm -rf "$APP_DIR/web.prev"
    [ -d "$APP_DIR/web" ] && mv "$APP_DIR/web" "$APP_DIR/web.prev"
    mv "$WEB_NEW" "$APP_DIR/web"
    log "==> web swapped"
  else
    log "==> ERROR: build web tidak menghasilkan folder build/"
    exit 1
  fi
else
  log "==> web tidak berubah, skip."
fi

log "Deployment completed successfully for $REPO"
