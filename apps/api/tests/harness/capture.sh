#!/usr/bin/env bash
# capture.sh — ambil respons app (biasanya Java) untuk semua endpoint, simpan ke
# tests/golden/<nama>.<status>.json + .meta + order.txt.
#
# Pemakaian:
#   ./capture.sh [base-url] [out-dir]
# Default: base-url=http://127.0.0.1:8499, out-dir=../golden (relatif skrip ini).
#
# Syarat DB target: KOSONG (fresh migrasi). capture.sh akan mem-bootstrap owner
# pertama, login, lalu seed data uji. Jalankan terhadap DB uji (fond_nim), BUKAN
# produksi. Lihat README.md.
set -eo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh"
. "$HERE/seed.sh"

BASE_URL="${1:-http://127.0.0.1:8499}"
OUT="${2:-$HERE/../golden}"
ORDER_FILE="$OUT/order.txt"
COOKIE_JAR="$HERE/.capture-cookies.txt"
STATE_FILE="$HERE/.capture-state.env"
TMP=$(mktemp -d)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "capture: $BASE_URL -> $OUT"
rm -rf "$OUT"
mkdir -p "$OUT"

if ! curl -sS --max-time 10 -o /dev/null "$BASE_URL/api/ping"; then
    echo "FATAL: tidak bisa menjangkau $BASE_URL (app jalan?)" >&2
    exit 2
fi

run_sequence

echo ""
n=$(find "$OUT" -name '*.json' | wc -l | tr -d ' ')
echo "golden: $n body tersimpan di $OUT"

# Verifikasi gotcha: cookie harness tidak boleh punya atribut Secure (http).
if grep -qi '; secure' "$OUT"/*.meta 2>/dev/null; then
    echo ""
    echo "PERINGATAN: ada Set-Cookie dengan atribut 'Secure' — curl via http tidak" >&2
    echo "akan mengirim cookie balik. Set FOND_AUTH_COOKIE_SECURE=false di container." >&2
else
    echo "cek cookie: tidak ada atribut 'Secure' (benar untuk harness http)"
fi
