#!/usr/bin/env bash
# backup-pre-deploy.sh — dump fond sebelum migrasi jalan, supaya deploy yang
# membawa migrasi punya titik kembali.
#
# Usage: backup-pre-deploy.sh [rev]     (default rev = "manual")
# Output: /srv/qouver/backups/pre-deploy/<rev>-<timestamp>.dump
#
# `fond.nim` menjalankan runMigrations saat start, jadi setiap deploy `apps/api`
# bisa mengubah skema. Dump harian jam 02:00 tidak menutupi deploy sore: tanpa
# berkas ini, migrasi yang salah menghapus sisa hari itu.
#
# Dump yang tidak bisa dibaca bukan backup: divalidasi `pg_restore --list`, dan
# kalau DB punya tabel, daftar itu harus memuat definisi tabel. Diadaptasi dari
# kran/scripts/backup-pre-deploy.sh (OPS-7, T-131); dipanggil deploy-vps.sh
# secara fail-closed.
set -euo pipefail

# Dump ini memuat PII klien, invoice dan pembayaran. Tanpa umask, `>` membuat
# berkas 0644 dan direktori 0755: terbaca user lain di host. Ditemukan
# 2026-12-06 pada empat dump lama di qouver1, lalu dirapatkan manual.
umask 077

REV="${1:-manual}"
BACKUP_ROOT="${FOND_BACKUP_ROOT:-/srv/qouver/backups}"
DEST_DIR="$BACKUP_ROOT/pre-deploy"
PG_CONTAINER="${FOND_PG_CONTAINER:-qouver-postgres}"
PG_SUPERUSER="${FOND_PG_SUPERUSER:-qouver}"
DB_NAME="${FOND_DB_NAME:-fond}"

mkdir -p "$DEST_DIR"
# `umask` hanya mengatur berkas baru; direktori yang sudah ada tetap 0755.
# Kencangkan juga supaya isi lama tidak terbaca user lain di host.
chmod 700 "$DEST_DIR"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
out="$DEST_DIR/${REV}-${stamp}.dump"
echo "==> pre-deploy dump $DB_NAME -> $out"
podman exec "$PG_CONTAINER" pg_dump -U "$PG_SUPERUSER" -Fc "$DB_NAME" >"$out"
size="$(wc -c <"$out" | tr -d ' ')"

# Ukuran tetap bukan ukuran keberhasilan: DB yang nyaris kosong sah-sah kecil.
# Yang diperiksa isinya.
if [ "$size" -lt 100 ]; then
  echo "ERROR: dump hanya $size byte — pg_dump hampir pasti gagal" >&2
  rm -f "$out"
  exit 1
fi
if ! listing="$(podman exec -i "$PG_CONTAINER" pg_restore --list <"$out" 2>/dev/null)"; then
  echo "ERROR: pg_restore --list gagal — dump korup" >&2
  rm -f "$out"
  exit 1
fi
objects="$(podman exec "$PG_CONTAINER" psql -U "$PG_SUPERUSER" -d "$DB_NAME" -Atc \
  "select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where c.relkind in ('r','p') and n.nspname not in ('pg_catalog','information_schema')" |
  tr -d ' ')"

# Count the entries rather than grep for the word: the archive names both `TABLE`
# and `TABLE DATA`, and a word match cannot say how much it found. On 2026-11-24
# this gate refused a valid 3 MB dump of a 17-table database ("tidak memuat definisi
# tabel apa pun") during a deploy where a second webhook arrived four seconds later,
# and the same script passed five manual reruns minutes later. The cause was never
# reproduced, so the gate now retries an empty listing once before refusing, and
# prints what it saw when it does refuse.
count_tables() {
  printf '%s\n' "$1" | awk '$0 ~ /TABLE / && $0 !~ /TABLE DATA/ {n++} END {print n+0}'
}
tables_in_dump="$(count_tables "$listing")"
if [ "${objects:-0}" -gt 0 ] && [ "${tables_in_dump:-0}" -eq 0 ]; then
  echo "==> ulang: daftar arsip kosong padahal $DB_NAME punya $objects tabel, baca lagi sekali" >&2
  sleep 1
  listing="$(podman exec -i "$PG_CONTAINER" pg_restore --list <"$out" 2>/dev/null || true)"
  tables_in_dump="$(count_tables "$listing")"
fi
if [ "${objects:-0}" -gt 0 ] && [ "${tables_in_dump:-0}" -eq 0 ]; then
  echo "ERROR: $DB_NAME punya $objects tabel tetapi dump tidak memuat definisi tabel apa pun — dump tidak lengkap" >&2
  echo "       dump $size byte, daftar arsip ${#listing} karakter, $(printf '%s\n' "$listing" | grep -c . ) baris tidak kosong" >&2
  echo "       awal daftar: $(printf '%s\n' "$listing" | head -3 | tr '\n' ' ')" >&2
  rm -f "$out"
  exit 1
fi
if [ "${objects:-0}" -eq 0 ]; then
  echo "==> catatan: $DB_NAME masih kosong (0 tabel) — dump $size byte itu wajar untuk deploy pertama"
fi
echo "==> ok: $out ($size byte, terverifikasi)"

# Retensi: tiap deploy bermigrasi menambah satu berkas penuh. Simpan N terbaru,
# dan hapus hanya setelah dump baru terbukti terbaca, jadi kegagalan di atas
# tidak pernah mengurangi cadangan yang ada.
#
# Urutkan menurut WAKTU, bukan nama. Nama berkas diawali hash revisi
# (`<rev>-<timestamp>Z.dump`), jadi `sort -r` mengurutkan hash dulu: dump yang
# hash-nya kebetulan lebih kecil dianggap paling tua dan bisa terhapus, termasuk
# dump yang baru saja dibuat. Terjadi 2026-11-24: lima dump sah keluar dari
# jendela retensi karena nama berkas diagnostik menggeser urutannya.
KEEP="${FOND_PREDEPLOY_KEEP:-10}"
case "$KEEP" in '' | *[!0-9]*) KEEP=10 ;; esac
[ "$KEEP" -ge 1 ] || KEEP=1
removed=0
while IFS= read -r old_dump; do
  [ -n "$old_dump" ] || continue
  # Jangan pernah menghapus dump yang baru saja ditulis dan diverifikasi.
  [ "$old_dump" = "$out" ] && continue
  rm -f "$old_dump" && removed=$((removed + 1))
done < <(find "$DEST_DIR" -maxdepth 1 -type f -name '*.dump' -print0 2>/dev/null \
  | xargs -0 ls -1t 2>/dev/null | tail -n +"$((KEEP + 1))")
if [ "$removed" -gt 0 ]; then
  echo "==> retensi: $removed dump lama dihapus (menyimpan $KEEP terbaru)"
fi
