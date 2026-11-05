#!/usr/bin/env bash
# Deploy fond — pola SAMA dengan cbs/sds/majadu: build DI VPS.
# Tanpa registry, tanpa GHCR, tanpa secrets GitHub.
#
#   - API : podman build (image Nim) -> localhost/fond-api:local
#   - Web : npm run build -> folder statis (Caddy serve)
#
# Kontrak tetap: ref-guard fail-closed, fetch+reset, health gate.
set -euo pipefail

# Node 26 no longer ships corepack; pnpm lives in ~/.local/share/pnpm/bin.
export PATH="$HOME/.local/share/fnm/current/bin:$HOME/.local/share/fnm/aliases/default/bin:$HOME/.local/share/pnpm/bin:$HOME/.local/bin:$PATH"

REPO="${1:-fond}"
REF="${2:-}"
LOG="/srv/qouver/apps/fond/logs/deploy.log"
APP_DIR="/srv/qouver/apps/fond"
mkdir -p "$APP_DIR/logs"
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

# Rollback bila fond-api tidak sehat setelah update
rollback() {
  log "==> Melakukan rollback ke versi sebelumnya..."
  if podman image exists localhost/fond-api:prev; then
    log "==> rollback container: tag localhost/fond-api:prev -> :local"
    podman tag localhost/fond-api:prev localhost/fond-api:local
    systemctl --user restart fond-api 2>&1 | tee -a "$LOG" || true
  fi
  if [ -d "$APP_DIR/web.prev" ]; then
    log "==> rollback web: kembalikan web.prev"
    rm -rf "$APP_DIR/web"
    mv "$APP_DIR/web.prev" "$APP_DIR/web"
    restorecon -RF "$APP_DIR/web/" 2>&1 | tail -2 | tee -a "$LOG" || true
  fi
}

# Tunggu fond-api sehat; bila tidak, hentikan deploy (exit 1) — jangan "sukses" palsu.
wait_healthy() {
  local healthy=0
  for i in $(seq 1 15); do
    if curl -fsS --max-time 3 http://127.0.0.1:8099/q/health/live >/dev/null 2>&1; then
      healthy=1
      break
    fi
    sleep 2
  done
  if [ "$healthy" -eq 1 ]; then
    log "==> fond-api healthy"
  else
    log "==> ERROR: fond-api tidak sehat setelah restart; auto-rollback dan hentikan deploy"
    rollback
    exit 1
  fi
}

log "Deploy trigger received for: $REPO ref=$REF"

# Fail-closed: hanya deploy untuk push ke branch main. REF kosong/event lain = skip.
if [ "$REF" != "refs/heads/main" ]; then
  log "==> skip: ref=${REF:-<kosong>} (bukan main)"
  exit 0
fi

# Lock: satu deploy pada satu waktu (mencegah webhook berbalapan)
exec 9>"$APP_DIR/.deploy.lock"
if ! flock -w 1200 9; then
  log "==> deploy lain sedang berjalan; keluar tanpa menunggu"
  exit 1
fi

: "${FOND_GIT_URL:=github-fond:nferdazel/fond.git}"

MONO_DIR="$APP_DIR/monorepo"
STATE_FILE="$APP_DIR/.deployed_rev"   # revisi yang terakhir BENAR-BENAR di-build
IS_FIRST=0

if [ -d "$MONO_DIR/.git" ]; then
  cd "$MONO_DIR"
  # Bandingkan dengan revisi yang terakhir di-build (state), bukan HEAD git.
  # Ini mencegah deploy terlewat saat dua push cepat (HEAD sudah bergerak).
  if [ -f "$STATE_FILE" ]; then
    OLD_REV=$(cat "$STATE_FILE")
  else
    OLD_REV=""
  fi
  git fetch origin main && git reset --hard origin/main 2>&1 | tee -a "$LOG"
  NEW_REV=$(git rev-parse HEAD 2>/dev/null || echo "")
  if [ -n "$OLD_REV" ] && [ "$OLD_REV" != "$NEW_REV" ]; then
    CHANGED_FILES=$(git diff --name-only "$OLD_REV" "$NEW_REV" -- ':(exclude)*.md' 2>/dev/null || printf '%s\n' apps/api/ apps/web/)
  else
    # Tidak ada state (deploy pertama) atau revisi sama: build semua untuk aman.
    CHANGED_FILES="$(printf '%s\n' apps/api/ apps/web/)"
  fi
else
  log "Cloning fond -> $MONO_DIR"
  git clone "$FOND_GIT_URL" "$MONO_DIR" 2>&1 | tee -a "$LOG"
  NEW_REV=$(git -C "$MONO_DIR" rev-parse HEAD 2>/dev/null || echo "")
  CHANGED_FILES="$(printf '%s\n' apps/api/ apps/web/)"
  IS_FIRST=1
fi

# Self-update: samakan script server dengan versi di repo agar tidak drift.
# Perubahan deploy-vps.sh berlaku pada deploy BERIKUTNYA.
#
# PENTING: ganti lewat rename (`mv`), JANGAN `cp` langsung ke SELF_SCRIPT.
# `cp -f` ke inode yang sedang dieksekusi membuat bash membaca file terpotong
# dan deploy berhenti di tengah tanpa error (terjadi 2026-10-12). `mv` memberi
# inode BARU sehingga proses yang sedang jalan tetap membaca isi lama.
REPO_SCRIPT="$MONO_DIR/ops/scripts/deploy-vps.sh"
SELF_SCRIPT="$APP_DIR/scripts/deploy-vps.sh"
if [ -f "$REPO_SCRIPT" ] && ! cmp -s "$REPO_SCRIPT" "$SELF_SCRIPT"; then
  TMP_SCRIPT="$SELF_SCRIPT.new.$$"
  cp -f "$REPO_SCRIPT" "$TMP_SCRIPT" && chmod +x "$TMP_SCRIPT" && mv -f "$TMP_SCRIPT" "$SELF_SCRIPT" \
    && log "==> scripts/deploy-vps.sh diperbarui dari repo (berlaku deploy berikutnya)"
fi

# Sync helper scripts so the server copies do not drift from the repo.
for helper in smoke.sh rollback.sh; do
  SRC="$MONO_DIR/ops/scripts/$helper"
  DST="$APP_DIR/scripts/$helper"
  if [ -f "$SRC" ] && ! cmp -s "$SRC" "$DST"; then
    cp -f "$SRC" "$DST.new.$$" && chmod +x "$DST.new.$$" && mv -f "$DST.new.$$" "$DST" \
      && log "==> scripts/$helper diperbarui dari repo"
  fi
done

# Self-update unit quadlet: samakan unit di ~/.config/containers/systemd dengan
# repo, agar tak drift. daemon-reload agar unit baru dipakai saat restart di bawah.
REPO_UNIT="$MONO_DIR/ops/systemd/fond-api.container"
UNIT_DIR="$HOME/.config/containers/systemd"
LIVE_UNIT="$UNIT_DIR/fond-api.container"
UNIT_CHANGED=0
if [ -f "$REPO_UNIT" ]; then
  mkdir -p "$UNIT_DIR"
  if ! cmp -s "$REPO_UNIT" "$LIVE_UNIT"; then
    cp -f "$REPO_UNIT" "$LIVE_UNIT" \
      && systemctl --user daemon-reload \
      && UNIT_CHANGED=1 \
      && log "==> unit fond-api.container diperbarui dari repo"
  fi
fi

# ── 1. API (build image di VPS) ──
if echo "$CHANGED_FILES" | grep -q "^apps/api/" || [ "$IS_FIRST" -eq 1 ]; then
  log "==> Build API (image)..."
  cd "$MONO_DIR/apps/api"
  # Simpan tag image lama untuk auto-rollback bila start/healthcheck gagal
  if podman image exists localhost/fond-api:local; then
    podman tag localhost/fond-api:local localhost/fond-api:prev 2>/dev/null || true
  fi
  podman build -t localhost/fond-api:local . 2>&1 | tail -15 | tee -a "$LOG"
  systemctl --user restart fond-api 2>&1 | tee -a "$LOG"
  sleep 4
  systemctl --user is-active fond-api 2>&1 | tee -a "$LOG"

  wait_healthy
fi

# Bila unit berubah tapi API tidak di-restart di blok atas, terapkan unit baru.
if [ "$UNIT_CHANGED" -eq 1 ] && ! echo "${CHANGED_FILES:-}" | grep -q "^apps/api/"; then
  log "==> unit berubah; restart fond-api agar unit baru berlaku"
  systemctl --user restart fond-api 2>&1 | tee -a "$LOG"
  sleep 3
  systemctl --user is-active fond-api 2>&1 | tee -a "$LOG"
  wait_healthy
fi

# ── 2. Web (statis) ──
if echo "$CHANGED_FILES" | grep -q "^apps/web/" || [ "$IS_FIRST" -eq 1 ]; then
  log "==> Build web (static)..."
  cd "$MONO_DIR"
  pnpm install --frozen-lockfile 2>&1 | tail -5 | tee -a "$LOG"
  pnpm --filter fond-web build 2>&1 | tail -10 | tee -a "$LOG"

  if [ -d "$MONO_DIR/apps/web/build" ]; then
    WEB_NEW="$APP_DIR/web.new"
    rm -rf "$WEB_NEW"
    cp -a "$MONO_DIR/apps/web/build" "$WEB_NEW"
    rm -rf "$APP_DIR/web.prev"
    [ -d "$APP_DIR/web" ] && mv "$APP_DIR/web" "$APP_DIR/web.prev"
    mv "$WEB_NEW" "$APP_DIR/web"
    # SELinux: file baru berlabel var_t -> tidak bisa dibaca Caddy.
    # Terapkan httpd_sys_content_t (fcontext sudah didefinisikan di server).
    restorecon -RF "$APP_DIR/web/" 2>&1 | tail -2 | tee -a "$LOG" || true
    log "==> web swapped"
  else
    log "==> ERROR: build web tidak menghasilkan folder build/"
    exit 1
  fi
fi

log "Deployment completed successfully for $REPO"

# Catat revisi yang sudah di-build, untuk perbandingan deploy berikutnya.
if [ -n "${NEW_REV:-}" ]; then
  echo "$NEW_REV" > "$STATE_FILE"
fi
