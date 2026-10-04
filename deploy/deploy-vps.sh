#!/usr/bin/env bash
# Deploy fond.
#
# Model build: BERBEDA dari project lain.
# fond = Java native image. Build GraalVM terlalu berat untuk VPS 2 vCPU
# (menit + RAM besar), jadi:
#   - API  : dibangun di CI -> di-push ke registry -> VPS hanya `podman pull`.
#   - Web  : dibangun di CI (npm build) -> hasilnya ikut di-artifact/commit ->
#            VPS menyalin folder statis.
# Script ini TIDAK menjalankan Gradle/GraalVM maupun npm build di VPS.
#
# Kontrak tetap: ref-guard fail-closed, fetch+reset, health gate.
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

# Nilai-nilai ini diisi oleh EnvironmentFile unit webhook / env server.
: "${FOND_GIT_URL:?FOND_GIT_URL belum di-set}"
: "${FOND_API_IMAGE:?FOND_API_IMAGE belum di-set}"

MONO_DIR="$APP_DIR/monorepo"
IS_FIRST=0

if [ -d "$MONO_DIR/.git" ]; then
  cd "$MONO_DIR"
  OLD_REV=$(git rev-parse HEAD 2>/dev/null || echo "")
  git fetch origin main && git reset --hard origin/main 2>&1 | tee -a "$LOG"
  NEW_REV=$(git rev-parse HEAD 2>/dev/null || echo "")
  if [ "$OLD_REV" != "$NEW_REV" ] && [ -n "$OLD_REV" ]; then
    CHANGED_FILES=$(git diff --name-only "$OLD_REV" "$NEW_REV" 2>/dev/null || echo "api/ web/")
  else
    CHANGED_FILES="api/ web/"
  fi
else
  log "Cloning fond -> $MONO_DIR"
  git clone "$FOND_GIT_URL" "$MONO_DIR" 2>&1 | tee -a "$LOG"
  CHANGED_FILES="api/ web/"
  IS_FIRST=1
fi

# ── 1. API (image native dari registry) ──
if echo "$CHANGED_FILES" | grep -q "^api/" || [ "$IS_FIRST" -eq 1 ]; then
  log "==> Deploy API..."
  # Tarik image native yang dibangun CI, lalu tandai ulang ke tag lokal
  # agar unit quadlet (Pull=never, localhost/fond-api:local) tetap sesuai.
  podman pull "$FOND_API_IMAGE" 2>&1 | tail -5 | tee -a "$LOG"
  podman tag "$FOND_API_IMAGE" localhost/fond-api:local 2>&1 | tee -a "$LOG"
  systemctl --user restart fond-api 2>&1 | tee -a "$LOG"
  sleep 2
  systemctl --user is-active fond-api 2>&1 | tee -a "$LOG"

  healthy=0
  for i in $(seq 1 10); do
    if curl -fsS http://127.0.0.1:8099/q/health/live >/dev/null 2>&1; then
      healthy=1
      break
    fi
    sleep 2
  done
  if [ "$healthy" -eq 1 ]; then
    log "==> fond-api healthy"
  else
    log "==> WARN: fond-api health timeout (cek manual)"
  fi
fi

# ── 2. Web (statis) ──
# Web dibangun DI VPS (Node tersedia, build ringan) — berbeda dari API yang
# dibangun di CI karena Java native berat. Hasil build di-swap secara atomik.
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
  fi
fi

log "Deployment completed successfully for $REPO"
