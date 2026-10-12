#!/usr/bin/env bash
# diff.sh — bandingkan golden vs API yang sedang jalan (untuk port Nim).
#
# Pemakaian:
#   ./diff.sh <base-url>            # replay semua request ke base-url, bandingkan vs golden
#   ./diff.sh --actual-dir <dir>    # bandingkan golden vs direktori hasil capture lain
#
# Opsi:
#   --golden <dir>   (default: ../golden)
#
# Mode live: syarat DB target KOSONG (fresh migrasi), sama seperti saat capture —
# diff.sh mem-bootstrap + seed sendiri agar state identik. Bukan untuk produksi.
#
# Exit: 0 semua sama · 1 ada beda · 2 error pemakaian/setup.
set -eo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh"
. "$HERE/seed.sh"

GOLDEN="$HERE/../golden"
ACTUAL_DIR=""
BASE_URL=""

while [ $# -gt 0 ]; do
    case "$1" in
        --golden)
            GOLDEN="$2"
            shift 2
            ;;
        --actual-dir)
            ACTUAL_DIR="$2"
            shift 2
            ;;
        -h | --help)
            sed -n '2,16p' "$0"
            exit 0
            ;;
        *)
            BASE_URL="$1"
            shift
            ;;
    esac
done

WORK=$(mktemp -d)
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

if [ -n "$ACTUAL_DIR" ]; then
    echo "diff (offline): $GOLDEN vs $ACTUAL_DIR"
    TMP="$WORK"
    compare_dirs "$GOLDEN" "$ACTUAL_DIR"
    exit $?
fi

if [ -z "$BASE_URL" ]; then
    echo "usage: diff.sh <base-url> | diff.sh --actual-dir <dir> [--golden <dir>]" >&2
    exit 2
fi

echo "diff (live): $BASE_URL vs $GOLDEN"
OUT="$WORK/actual"
ORDER_FILE="$OUT/order.txt"
COOKIE_JAR="$WORK/cookies.txt"
STATE_FILE="$WORK/state.env"
TMP="$WORK"

if ! curl -sS --max-time 10 -o /dev/null "$BASE_URL/api/ping"; then
    echo "FATAL: tidak bisa menjangkau $BASE_URL (app jalan?)" >&2
    exit 2
fi

run_sequence

echo ""
compare_dirs "$GOLDEN" "$OUT"
