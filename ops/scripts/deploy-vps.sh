#!/usr/bin/env bash
# Deploy fond — sama dengan cbs/sds/qouver: build hanya di GitHub, host hanya menarik image.
#
#   - API : ghcr.io/nferdazel/fond-api:sha-<7> -> localhost/fond-api:local
#   - Web : ghcr.io/nferdazel/fond-web:sha-<7> -> pohon statis untuk rollback
#           DAN localhost/fond-web:local (unit nginx yang Caddy layani di 8094)
#
# Caddy di host sudah `reverse_proxy 127.0.0.1:8094` (2026-11-26). Pohon statis
# tetap ditulis tiap deploy sebagai target rollback bila blok itu dibalik.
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

# CI publishes an image only after every gate job is green, and the push reaches
# this host before that. A tag that is not in the registry yet is therefore
# waited for, not read as "this half did not change": the single attempt used to
# keep the previous revision for good whenever the gate was slower than the
# webhook. Anything other than a missing tag (auth, network, 5xx) fails at once.
IMAGE_WAIT_ATTEMPTS="${IMAGE_WAIT_ATTEMPTS:-45}"   # 45 x 20s = 15 min

# 0 = pulled, 1 = still absent after the window, 2 = a real pull error
pull_when_published() {
  local ref="$1" out="$2" attempt=1
  while :; do
    if podman pull "$ref" >"$out" 2>&1; then return 0; fi
    if ! grep -qiE 'manifest unknown|no such manifest|manifest for .* not found|name unknown' "$out"; then
      return 2
    fi
    [ "$attempt" -lt "$IMAGE_WAIT_ATTEMPTS" ] || return 1
    log "==> $ref belum ada di registry (gate atau job image masih berjalan), percobaan $attempt dari $IMAGE_WAIT_ATTEMPTS"
    attempt=$((attempt + 1))
    sleep 20
  done
}

# A tag is a file name until the bytes state their own digest. Resolve the digest
# of what was just pulled, then verify and tag that digest, so a tag moved
# between pull and verify cannot point the local tag at unverified bytes.
#
# One tag carries TWO digests: the multi-arch image index that CI signed, and the
# per-arch manifest podman resolved to. Their order in RepoDigests is not stable,
# so `head -1` was a coin flip — on 2026-11-16 it picked the per-arch digest, cosign
# rejected it and the deploy aborted with the web left on the old image. The
# manifest list in the registry says which digests are its children (mediaType
# decides, not position); the index is the one left over. No index means an empty
# result and a loud failure in the caller — never a per-arch digest presented as
# the signed one.
INDEX_MEDIA_TYPES="application/vnd.oci.image.index.v1+json application/vnd.docker.distribution.manifest.list.v2+json"
pulled_digest() {
  local ref="$1" list media children cand index=""
  list="$(podman manifest inspect "$ref" 2>/dev/null || true)"
  media="$(printf '%s' "$list" | sed -n 's/.*"mediaType" *: *"\([^"]*\)".*/\1/p' | head -1)"
  case " $INDEX_MEDIA_TYPES " in
    *" ${media:-none} "*) ;;
    *) return 0 ;;
  esac
  # Index manifests hold no layer/config digests, only their children's.
  # The same digest is recorded under two repository names once the image has
  # also been tagged :local (ghcr.io/... and localhost/...). Count distinct
  # digests, or a re-deploy of the same commit looks like two non-children and
  # returns empty — measured on qouver1, 2026-11-16.
  children=" $(printf '%s' "$list" | sed -n 's/.*"digest" *: *"\(sha256:[0-9a-f]*\)".*/\1/p' | tr '\n' ' ') "
  while read -r cand; do
    [ -n "$cand" ] || continue
    case "$children" in *" ${cand##*@} "*) continue ;; esac
    # Two non-children is an unknown shape: return empty rather than guess.
    [ -z "$index" ] || return 0
    index="$cand"
  done <<EOF
$(podman image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$ref" 2>/dev/null \
    | grep -F '@sha256:' | sort | awk -F'@' '!seen[$2]++' || true)
EOF
  printf '%s' "$index"
}

# CI signs the image right after pushing it, so the signature artifact is not
# readable for a few seconds: on 2026-11-16 a verify ~5s after the pull failed
# while the same digest passed seconds later. Bounded retry, then the same
# fail-closed abort as before — an unverified digest is never tagged, and a
# registry that never answers is not a pass.
#
# 15s was too tight and cost a deploy on 2026-11-24: the `Image: api` job reported
# `Sign the digest: success`, the deploy still failed five verifies in 15s, and the
# same digest verified by hand a minute later. A signature that exists only after
# the registry has propagated it is not a lie about the image, so the window is
# wider now — still bounded, and still fail-closed when it runs out.
COSIGN_ATTEMPTS="${COSIGN_ATTEMPTS:-10}"    # 10 x 6s = 60s of tolerance
COSIGN_RETRY_DELAY="${COSIGN_RETRY_DELAY:-6}"
verify_signature() {
  local digest="$1" attempt=1
  while :; do
    if cosign verify "$digest" \
      --certificate-identity-regexp "^https://github.com/nferdazel/fond/" \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null 2>&1; then
      if [ "$attempt" -gt 1 ]; then
        log "==> cosign verify lolos pada percobaan $attempt untuk ${digest##*@}"
      fi
      return 0
    fi
    [ "$attempt" -lt "$COSIGN_ATTEMPTS" ] || return 1
    log "==> cosign verify belum lolos untuk ${digest##*@} (percobaan $attempt dari $COSIGN_ATTEMPTS), ulang dalam ${COSIGN_RETRY_DELAY}s"
    attempt=$((attempt + 1))
    sleep "$COSIGN_RETRY_DELAY"
  done
}

# ── image retention: :local and :prev, nothing else ─────────────────────────
# Moving :prev or :local leaves the image they used to name with no tag at all,
# which `podman images` shows as <none> and nothing ever removes. Three of those
# had accumulated on qouver1 by 2026-11-24 while the container-retention rule
# itself still read as satisfied.
#
# Deliberately by ID and not by name: a dangling image has lost its name, so a
# `reference=` filter cannot find it. The caller passes the IDs that were held
# before the rotation and the two that are held after; anything old that is held
# by neither is what the rotation just orphaned.
#
# `podman image prune -a` is not used: it would take every untagged image on the
# host, including another app's :prev between its own rotation steps.
drop_orphaned_image() {
  local name="$1" old_prev="${2:-}" old_local="${3:-}" new_local="${4:-}" new_prev="${5:-}" id
  for id in "$old_prev" "$old_local"; do
    [ -n "$id" ] || continue
    case "$id" in "$new_local" | "$new_prev") continue ;; esac
    if podman image exists "$id" 2>/dev/null && podman rmi "$id" >/dev/null 2>&1; then
      log "==> retensi: image $name tanpa tag ${id:0:12} dihapus (:local/:prev saja)"
    fi
  done
}

# ── ops events (fond observability) ──────────────────────────────────────────
# deploy.start / deploy.ok / deploy.fail go to fond's ingest endpoint.
# Best effort by design: an empty FOND_OPS_URL turns the hook off, and a post
# that fails can never change this script's exit status (no set -e abort).
OPS_URL="${FOND_OPS_URL:-}"
OPS_TOKEN="${FOND_OPS_TOKEN:-}"
OPS_APP="${FOND_OPS_APP:-fond}"
OPS_DROPPED=0

# %3N is GNU date; the odd value BSD date returns falls back to whole seconds.
now_ms() {
  local n
  n=$(date +%s%3N 2>/dev/null || true)
  case "$n" in
    ''|*[!0-9]*) n=$(( $(date +%s) * 1000 )) ;;
  esac
  printf '%s' "$n"
}
SCRIPT_START_MS=$(now_ms)
ms_since_start() { echo $(( $(now_ms) - SCRIPT_START_MS )); }

# Values reach a JSON string: keep only what git and the webhook can produce.
json_safe() { printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9._/@:+-'; }

ops_drop() {
  if [ "$OPS_DROPPED" -eq 0 ]; then
    OPS_DROPPED=1
    log "ops: event dropped"
  fi
  return 0
}

# ops_post <kind> <severity> <exit_code> [duration_ms]
ops_post() {
  local kind="$1" severity="$2" exit_code="$3" dur_ms="${4:-0}" body code
  [ -n "$OPS_URL" ] || return 0
  # Token base64url/hex only. Anything else is a misconfiguration, and writing
  # it into a curl config line would corrupt the header, so it never gets there.
  if [ -n "$OPS_TOKEN" ] && [ "$(printf '%s' "$OPS_TOKEN" | tr -cd 'A-Za-z0-9._~+/=-')" != "$OPS_TOKEN" ]; then
    ops_drop
    return 0
  fi
  # app at the event top level is a self-declaration the handler compares with
  # the token's app (403 app_mismatch on a mismatch), so a wrong token surfaces
  # instead of quietly filing the deploy under another app. attrs.app stays.
  body=$(printf '{"events":[{"app":"%s","kind":"%s","severity":"%s","ts":"%s","duration_ms":%s,"attrs":{"app":"%s","ref":"%s","commit":"%s","exit_code":%s}}]}' \
    "$(json_safe "$OPS_APP")" "$kind" "$severity" "$(date -u '+%Y-%m-%dT%H:%M:%S.000Z')" "$dur_ms" \
    "$(json_safe "$OPS_APP")" "$(json_safe "$REF")" "$(json_safe "${NEW_REV:-unknown}")" "$exit_code")
  # Headers travel through curl's config stream on stdin, never argv: /proc/<pid>/cmdline
  # is world-readable on the VPS, so `-H "Authorization: ..."` exposed the token to any ps.
  code=$(printf 'header = "Authorization: Bearer %s"\nheader = "Content-Type: application/json"\n' "$OPS_TOKEN" |
    curl -sS --max-time 5 --config - -o /dev/null -w '%{http_code}' \
      --data-binary "$body" \
      "${OPS_URL%/}/api/ops/events" 2>/dev/null || true)
  case "$code" in
    2[0-9][0-9]) return 0 ;;
  esac
  ops_drop
  return 0
}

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

# Rollback web image: :prev -> :local lalu restart unit 8094. Selama Caddy masih
# `root *`, prod tidak ikut bergerak; yang pulih hanya kontainer web-nya.
rollback_web() {
  if podman image exists localhost/fond-web:prev; then
    log "==> rollback web image: localhost/fond-web:prev -> :local"
    podman tag localhost/fond-web:prev localhost/fond-web:local
    systemctl --user restart fond-web 2>&1 | tee -a "$LOG" || true
  else
    log "==> rollback web image dilewati: tidak ada localhost/fond-web:prev"
  fi
}

# Tunggu fond-api sehat; bila tidak, hentikan deploy (exit 1) — jangan "sukses" palsu.
#
# Yang diuji `/q/health/ready`, bukan `/q/health/live`: live adalah string statis yang
# tidak menyentuh apa pun, jadi container yang mendengarkan 8099 sambil kehilangan DB
# lolos gate. ready menjalankan `SELECT 1` dan menjawab 503 bila Postgres tidak terjangkau
# (2026-11-21: setelah reboot, fond-api crash dengan "gagal koneksi PostgreSQL" — gate lama
# menyebut keadaan itu sehat). live tetap dicoba sebagai bukti bahwa prosesnya mendengarkan,
# supaya pesan gagal bisa menyebut mana dari keduanya yang merah.
wait_healthy() {
  local ready=0 live=0 want="" running=""
  for _ in $(seq 1 15); do
    if curl -fsS --max-time 3 http://127.0.0.1:8099/q/health/ready >/dev/null 2>&1; then
      ready=1
      break
    fi
    if curl -fsS --max-time 3 http://127.0.0.1:8099/q/health/live >/dev/null 2>&1; then
      live=1
    fi
    sleep 2
  done
  if [ "$ready" -eq 1 ]; then
    # ready 200 membuktikan ADA yang mendengarkan di 8099, bukan SIAPA. Restart
    # yang gagal meninggalkan container lama, dan container lama juga menjawab 200.
    # Jadi cocokkan image container yang hidup dengan image yang barusan ditag
    # :local. Versi web sudah memeriksa revisinya sejak 2026-11-16
    # (wait_healthy_web); separuh API belum, dan itu lubang yang sama.
    want="$(podman image inspect -f '{{.Id}}' localhost/fond-api:local 2>/dev/null || true)"
    running="$(podman container inspect -f '{{.Image}}' fond-api 2>/dev/null || true)"
    if [ -z "$want" ] || [ "$running" != "$want" ]; then
      log "==> ERROR: fond-api menjawab ready tetapi container berjalan dengan image '${running:-<kosong>}', bukan :local '${want:-<kosong>}'; auto-rollback dan hentikan deploy"
      rollback
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    log "==> fond-api healthy (ready: DB reachable, image ${want:7:12} sama dengan :local)"
  else
    log "==> ERROR: healthcheck gagal ref=$REF commit=${NEW_REV:-unknown} exit=1 durasi=$(ms_since_start)ms (live=$live ready=$ready); auto-rollback dan hentikan deploy"
    rollback
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  fi
}

# Tunggu fond-web (nginx) sehat DAN melaporkan revisi yang barusan ditarik.
# /healthz berisi {"rev":"<sha>","part":"web"} yang dicap saat build lewat
# build-arg GIT_REV, jadi rev yang tidak cocok berarti image lama yang masih
# jalan, bukan image commit ini.
wait_healthy_web() {
  local want="$1" body rev part
  rev=""; part=""
  for _ in $(seq 1 15); do
    body=$(curl -fsS --max-time 3 http://127.0.0.1:8094/healthz 2>/dev/null || true)
    if [ -n "$body" ]; then
      rev=$(printf '%s' "$body" | sed -n 's/.*"rev":"\([^"]*\)".*/\1/p')
      part=$(printf '%s' "$body" | sed -n 's/.*"part":"\([^"]*\)".*/\1/p')
      if [ "$part" = "web" ] && [ "$rev" = "$want" ]; then
        log "==> fond-web healthy rev=$rev"
        return 0
      fi
    fi
    sleep 2
  done
  log "==> ERROR: /healthz 8094 tidak melaporkan rev=$want (dapat rev=${rev:-<kosong>} part=${part:-<kosong>}); rollback web image dan hentikan deploy"
  rollback_web
  ops_post deploy.fail error 1 "$(ms_since_start)"
  exit 1
}

log "Deploy trigger received for: $REPO ref=$REF"

# Fail-closed: hanya deploy untuk push ke branch main. REF kosong/event lain = skip.
if [ "$REF" != "refs/heads/main" ]; then
  log "==> skip: ref=${REF:-<kosong>} (bukan main)"
  exit 0
fi

# Lock: satu deploy pada satu waktu (mencegah webhook berbalapan). Tunggu sampai
# 20 menit: push beruntun lebih baik mengantre daripada deploy-nya hilang, tapi
# tunggunya harus kelihatan di log — dulu pesan gagalnya bilang "tanpa menunggu"
# padahal `flock -w` menunggu 20 menit tanpa satu baris pun.
exec 9>"$APP_DIR/.deploy.lock"
if ! flock -n 9; then
  log "==> deploy lain sedang berjalan; menunggu lock sampai 20 menit"
  if ! flock -w 1200 9; then
    log "==> ERROR: deploy lain masih berjalan setelah 20 menit; keluar tanpa deploy"
    exit 1
  fi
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

# Revisi yang benar-benar di-build sudah diketahui di sini, bukan HEAD git saat
# webhook datang. Kabari fond bahwa build dimulai.
ops_post deploy.start info 0 "$(ms_since_start)" || true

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
for helper in smoke.sh rollback.sh backup-pre-deploy.sh; do
  SRC="$MONO_DIR/ops/scripts/$helper"
  DST="$APP_DIR/scripts/$helper"
  if [ -f "$SRC" ] && ! cmp -s "$SRC" "$DST"; then
    cp -f "$SRC" "$DST.new.$$" && chmod +x "$DST.new.$$" && mv -f "$DST.new.$$" "$DST" \
      && log "==> scripts/$helper diperbarui dari repo"
  fi
done

# Self-update unit quadlet: samakan unit di ~/.config/containers/systemd dengan
# repo, agar tak drift. daemon-reload agar unit baru dipakai saat restart di bawah.
# fond-web ikut: dulu hanya fond-api yang disync, jadi host baru tidak pernah
# punya unit 8094 dan flip Caddy akan menunjuk port kosong.
UNIT_DIR="$HOME/.config/containers/systemd"
UNIT_CHANGED=0
mkdir -p "$UNIT_DIR"
for unit in fond-api.container fond-web.container; do
  REPO_UNIT="$MONO_DIR/ops/systemd/$unit"
  LIVE_UNIT="$UNIT_DIR/$unit"
  [ -f "$REPO_UNIT" ] || continue
  if ! cmp -s "$REPO_UNIT" "$LIVE_UNIT"; then
    if cp -f "$REPO_UNIT" "$LIVE_UNIT" && systemctl --user daemon-reload; then
      log "==> unit $unit diperbarui dari repo"
      if [ "$unit" = "fond-api.container" ]; then
        UNIT_CHANGED=1
      fi
    fi
  fi
done

# ── 0. Pre-deploy dump (fail-closed) ──
# `fond.nim:75` menjalankan runMigrations saat start, jadi deploy `apps/api` bisa
# mengubah skema. Dump harian jam 02:00 tidak menutupi deploy sore, dan rollback
# image `:prev` tidak mengembalikan data. Jadi sebelum menyentuh container:
# dump dulu, dan bila dump tidak terbaca, jangan deploy.
# Script disalin dari repo oleh loop helper di atas, jadi tidak mungkin drift.
if echo "$CHANGED_FILES" | grep -q "^apps/api/" || [ "$IS_FIRST" -eq 1 ]; then
  PRE_DEPLOY_DUMP="$APP_DIR/scripts/backup-pre-deploy.sh"
  if [ ! -x "$PRE_DEPLOY_DUMP" ]; then
    log "==> ERROR: scripts/backup-pre-deploy.sh tidak ada — pre-migration dump wajib, deploy dibatalkan (container lama tidak disentuh)"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  fi
  if ! "$PRE_DEPLOY_DUMP" "${NEW_REV:0:12}" 2>&1 | tee -a "$LOG"; then
    log "==> ERROR: pre-migration dump gagal — deploy dibatalkan (container lama tidak disentuh)"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  fi
fi

# ── 1. API (image dari CI, bukan build di VPS) ──
if echo "$CHANGED_FILES" | grep -q "^apps/api/" || [ "$IS_FIRST" -eq 1 ]; then
  API_IMAGE="ghcr.io/nferdazel/fond-api:sha-${NEW_REV:0:7}"
  PULL_OUT="$(mktemp)"
  log "==> api: pulling $API_IMAGE"
  RC=0
  pull_when_published "$API_IMAGE" "$PULL_OUT" || RC=$?
  if [ "$RC" = "0" ]; then
    rm -f "$PULL_OUT"
    API_DIGEST="$(pulled_digest "$API_IMAGE")"
    if [ -z "$API_DIGEST" ]; then
      log "==> ERROR: image $API_IMAGE tidak menyebut digest image index (hanya per-arch manifest, atau manifest list tidak terbaca) — container lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    IMAGE_REV="$(podman inspect -f '{{ index .Labels "org.opencontainers.image.revision" }}' "$API_DIGEST" 2>/dev/null || true)"
    if [ "$IMAGE_REV" != "$NEW_REV" ]; then
      log "==> ERROR: image $API_IMAGE memuat revisi '${IMAGE_REV}', payload $NEW_REV — container lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    if ! verify_signature "$API_DIGEST"; then
      log "==> ERROR: cosign verify gagal untuk $API_DIGEST — container lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    # Simpan tag image lama untuk auto-rollback bila start/healthcheck gagal.
    # Hanya kalau image lama memang BERBEDA: `podman tag X:local X:prev` untuk
    # image yang sama membuat :prev menunjuk :local, rollback jadi no-op, dan
    # itulah yang terjadi pada 2026-11-24 ketika dua deploy menyusul revisi yang
    # sama (deploy kedua dari antrean webhook). :prev harus tetap image yang
    # benar-benar melayani sebelumnya.
    API_OLD_LOCAL="$(podman image inspect -f '{{.Id}}' localhost/fond-api:local 2>/dev/null || true)"
    API_OLD_PREV="$(podman image inspect -f '{{.Id}}' localhost/fond-api:prev 2>/dev/null || true)"
    if [ -n "$API_OLD_LOCAL" ] && [ "$API_OLD_LOCAL" != "$(podman image inspect -f '{{.Id}}' "$API_DIGEST" 2>/dev/null || true)" ]; then
      podman tag localhost/fond-api:local localhost/fond-api:prev 2>/dev/null || true
    fi
    podman tag "$API_DIGEST" localhost/fond-api:local
    podman rmi "$API_IMAGE" >/dev/null 2>&1 || true
    # Only :local and :prev may stay in the store; whatever the rotation just
    # untagged is removed here rather than left as <none> forever.
    drop_orphaned_image fond-api "$API_OLD_PREV" "$API_OLD_LOCAL" \
      "$(podman image inspect -f '{{.Id}}' localhost/fond-api:local 2>/dev/null || true)" \
      "$(podman image inspect -f '{{.Id}}' localhost/fond-api:prev 2>/dev/null || true)"
    log "==> api image pulled, digest ${API_DIGEST##*@} verified and tagged :local (revision $IMAGE_REV)"
    # A container that dies before READY makes `systemctl restart` return non-zero at once; under
    # `set -euo pipefail` that used to abort the deploy before wait_healthy and before rollback, while
    # .deployed_rev still named the old revision. The health gate decides the outcome, never the
    # restart's exit code, so a failed restart is a warning here. `tee` keeps the unit's own output in
    # the deploy log; the `|| log` after it catches the pipeline's non-zero under pipefail.
    systemctl --user restart fond-api 2>&1 | tee -a "$LOG" \
      || log "WARNING: restart fond-api returned non-zero; unit may be crash-looping, checking the health gate anyway"
    sleep 4
    # Informational only: `is-active` exits non-zero for an inactive unit, and aborting on it here
    # would skip wait_healthy exactly like the unguarded restart did.
    systemctl --user is-active fond-api 2>&1 | tee -a "$LOG" || true

    wait_healthy
  elif [ "$RC" = "1" ]; then
    # Masih tidak ada setelah seluruh jendela tunggu: gate merah, atau commit ini
    # tidak menghasilkan image API. Container lama tetap melayani, tetapi ini BUKAN
    # deploy sukses: kalau .deployed_rev ditulis di sini, deploy berikutnya
    # membandingkan dari revisi yang tidak pernah terpasang dan melewatkan
    # perubahan commit ini untuk selamanya.
    log "==> ERROR: api: image $API_IMAGE belum ada di registry setelah menunggu ${IMAGE_WAIT_ATTEMPTS} x 20s — deploy dibatalkan, container lama tetap melayani: $(tail -1 "$PULL_OUT")"
    rm -f "$PULL_OUT"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  else
    TAIL_OUT="$(tail -3 "$PULL_OUT" 2>/dev/null || true)"
    rm -f "$PULL_OUT"
    log "==> ERROR: pull image API gagal (registry/auth), deploy dihentikan: $TAIL_OUT"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  fi
fi

# Bila unit berubah tapi API tidak di-restart di blok atas, terapkan unit baru.
if [ "$UNIT_CHANGED" -eq 1 ] && ! echo "${CHANGED_FILES:-}" | grep -q "^apps/api/"; then
  log "==> unit berubah; restart fond-api agar unit baru berlaku"
  systemctl --user restart fond-api 2>&1 | tee -a "$LOG" \
    || log "WARNING: restart fond-api returned non-zero; unit may be crash-looping, checking the health gate anyway"
  sleep 3
  systemctl --user is-active fond-api 2>&1 | tee -a "$LOG" || true
  wait_healthy
fi

# ── 2. Web (statis) ──
# Build hanya terjadi di GitHub: image web yang sudah dibangun + ditandatangani CI ditarik,
# label revisinya diperiksa, pohon statisnya diekstrak ke folder yang dilayani Caddy, lalu
# image yang sama dipakai unit fond-web. Host tidak lagi menjalankan `pnpm build`.
if echo "$CHANGED_FILES" | grep -q "^apps/web/" || [ "$IS_FIRST" -eq 1 ]; then
  WEB_IMAGE="ghcr.io/nferdazel/fond-web:sha-${NEW_REV:0:7}"
  WEB_LOCAL="localhost/fond-web:local"
  PULL_LOG="$APP_DIR/logs/web-pull.last"
  log "==> web: pulling $WEB_IMAGE"
  RC=0
  pull_when_published "$WEB_IMAGE" "$PULL_LOG" || RC=$?
  if [ "$RC" = "0" ]; then
    WEB_DIGEST="$(pulled_digest "$WEB_IMAGE")"
    if [ -z "$WEB_DIGEST" ]; then
      log "==> ERROR: image web $WEB_IMAGE tidak menyebut digest image index (hanya per-arch manifest, atau manifest list tidak terbaca) — web lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    # Tag sha-<7> hanya nama berkas sampai image membuktikan commit-nya sendiri.
    WEB_REV="$(podman inspect -f '{{ index .Labels "org.opencontainers.image.revision" }}' "$WEB_DIGEST" 2>/dev/null || true)"
    if [ "$WEB_REV" != "$NEW_REV" ]; then
      log "==> ERROR: image web $WEB_IMAGE memuat revisi '${WEB_REV}', payload $NEW_REV — web lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi
    if ! verify_signature "$WEB_DIGEST"; then
      log "==> ERROR: cosign verify gagal untuk $WEB_DIGEST — web lama tidak disentuh"
      ops_post deploy.fail error 1 "$(ms_since_start)"
      exit 1
    fi

    WEB_CTR="fond-web-extract.$$"
    podman rm -f "$WEB_CTR" >/dev/null 2>&1 || true
    podman create --name "$WEB_CTR" "$WEB_DIGEST" >/dev/null
    WEB_NEW="$APP_DIR/web.new"
    rm -rf "$WEB_NEW"
    mkdir -p "$WEB_NEW"
    podman cp "$WEB_CTR:/usr/share/nginx/html/." "$WEB_NEW/"
    podman rm -f "$WEB_CTR" >/dev/null
    rm -rf "$APP_DIR/web.prev"
    if [ -d "$APP_DIR/web" ]; then mv "$APP_DIR/web" "$APP_DIR/web.prev"; fi
    mv "$WEB_NEW" "$APP_DIR/web"
    # SELinux: file baru berlabel var_t -> tidak bisa dibaca Caddy.
    restorecon -RF "$APP_DIR/web/" 2>&1 | tail -2 | tee -a "$LOG" || true
    log "==> web swapped from $WEB_DIGEST (revision $WEB_REV)"

    # ── 2b. Unit fond-web memakai image yang sama ──
    # Same rule as the API above: :prev only moves when the image really changes,
    # and whatever the rotation untagged is removed.
    WEB_OLD_LOCAL="$(podman image inspect -f '{{.Id}}' "$WEB_LOCAL" 2>/dev/null || true)"
    WEB_OLD_PREV="$(podman image inspect -f '{{.Id}}' localhost/fond-web:prev 2>/dev/null || true)"
    if [ -n "$WEB_OLD_LOCAL" ] && [ "$WEB_OLD_LOCAL" != "$(podman image inspect -f '{{.Id}}' "$WEB_DIGEST" 2>/dev/null || true)" ]; then
      podman tag "$WEB_LOCAL" localhost/fond-web:prev 2>/dev/null || true
    fi
    podman tag "$WEB_DIGEST" "$WEB_LOCAL"
    podman rmi "$WEB_IMAGE" >/dev/null 2>&1 || true
    drop_orphaned_image fond-web "$WEB_OLD_PREV" "$WEB_OLD_LOCAL" \
      "$(podman image inspect -f '{{.Id}}' localhost/fond-web:local 2>/dev/null || true)" \
      "$(podman image inspect -f '{{.Id}}' localhost/fond-web:prev 2>/dev/null || true)"
    log "==> web image: $WEB_IMAGE -> $WEB_LOCAL digest=$(podman image inspect --format '{{.Digest}}' "$WEB_LOCAL" 2>/dev/null || echo unknown)"
    # Same rule as the API restart above: a non-zero restart must not abort before
    # wait_healthy_web, which is the step that decides the outcome.
    systemctl --user restart fond-web 2>&1 | tee -a "$LOG" \
      || log "WARNING: restart fond-web returned non-zero; unit may be crash-looping, checking the health gate anyway"
    wait_healthy_web "$NEW_REV"
  elif [ "$RC" = "1" ]; then
    # Sama seperti API di atas: image yang tidak pernah datang bukan deploy sukses.
    # Web lama tetap melayani, dan .deployed_rev tidak boleh maju.
    log "==> ERROR: web: image $WEB_IMAGE belum ada di registry setelah menunggu ${IMAGE_WAIT_ATTEMPTS} x 20s — deploy dibatalkan, web lama tetap melayani: $(tail -1 "$PULL_LOG")"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  else
    log "==> ERROR: pull web image gagal (registry/auth), deploy dihentikan: $(tail -1 "$PULL_LOG")"
    ops_post deploy.fail error 1 "$(ms_since_start)"
    exit 1
  fi
fi

log "Deployment completed successfully for $REPO"

# Catat revisi yang sudah di-build, untuk perbandingan deploy berikutnya.
if [ -n "${NEW_REV:-}" ]; then
  echo "$NEW_REV" > "$STATE_FILE"
  api_digest="$(podman image inspect -f '{{.Digest}}' localhost/fond-api:local 2>/dev/null || true)"
  if [ -n "$api_digest" ]; then printf '%s %s\n' "$NEW_REV" "$api_digest" > "$APP_DIR/.deployed_image"; fi
  web_digest="$(podman image inspect -f '{{.Digest}}' localhost/fond-web:local 2>/dev/null || true)"
  if [ -n "$web_digest" ]; then printf '%s %s\n' "$NEW_REV" "$web_digest" > "$APP_DIR/.deployed_web_image"; fi
fi

# Build, health, web: semuanya lolos. Ini event terakhir sebelum exit 0.
ops_post deploy.ok info 0 "$(ms_since_start)" || true
