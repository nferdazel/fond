#!/usr/bin/env bash
# seed.sh — ciptakan data uji lewat REST API supaya respons list punya isi.
#
# Dipakai dua cara:
#   1. Sumber (source) oleh capture.sh/diff.sh: panggil seed_data BASE COOKIE STATE.
#   2. Berdiri sendiri: `./seed.sh [base-url] [state-file]` — login sendiri lalu seed.
#
# Anggapan: owner pertama sudah di-bootstrap (capture.sh yang melakukannya).
# DB harus KOSONG/migrasi-fresh agar id deterministik (client 1..2, dst.).
#
# JANGAN dipakai terhadap DB/kredensial produksi.

seed_data() {
    local base="$1" cookie="$2" state="$3"
    local tmp
    tmp=$(mktemp -d)

    local curl_common=(-sS --max-time 30 -H 'Content-Type: application/json' -b "$cookie" -c "$cookie")

    local login_status
    login_status=$(curl "${curl_common[@]}" -o "$tmp/login.json" -w '%{http_code}' \
        -X POST --data-raw "$LOGIN_BODY" "$base/api/auth/login")
    if [ "$login_status" != "200" ]; then
        echo "seed: login gagal (status $login_status) — sudah bootstrap?" >&2
        cat "$tmp/login.json" >&2 || true
        rm -rf "$tmp"
        return 1
    fi

    # helper: POST/PUT/PATCH, tulis body ke $tmp/r.json, cetak status HTTP
    _post() { # method path body
        curl "${curl_common[@]}" -o "$tmp/r.json" -w '%{http_code}' \
            -X "$1" --data-raw "$3" "$base$2"
    }
    # _post_ok METHOD PATH BODY — seperti _post, tetapi GAGAL KERAS bila status
    # bukan 2xx. Sebelumnya status tiap langkah dibuang (>/dev/null), sehingga
    # langkah yang gagal hanya menghasilkan id `null` dan dataset yang berbeda
    # tanpa satu pun pesan.
    _post_ok() { # method path body
        local status
        status=$(_post "$1" "$2" "$3")
        case "$status" in
            2??) return 0 ;;
            *)
                echo "seed: $1 $2 gagal (status $status)" >&2
                cat "$tmp/r.json" >&2 || true
                echo "" >&2
                return 1
                ;;
        esac
    }
    # _id — id dari $tmp/r.json; GAGAL KERAS bila body bukan JSON atau tanpa id.
    _id() {
        local v
        if ! v=$(jq -r '.id' "$tmp/r.json" 2>/dev/null); then
            echo "seed: respons bukan JSON — tidak bisa membaca id" >&2
            cat "$tmp/r.json" >&2 || true
            echo "" >&2
            return 1
        fi
        if [ -z "$v" ] || [ "$v" = "null" ]; then
            echo "seed: respons tidak memuat id" >&2
            cat "$tmp/r.json" >&2 || true
            echo "" >&2
            return 1
        fi
        printf '%s\n' "$v"
    }

    # ── clients: 1 IDR, 2 USD ──
    _post_ok POST /api/clients '{"name":"PT Harness Alpha","email":"alpha@example.test","phone":"+6281100001","address":"Jl. Alpha 1","taxId":"NPWP-A","defaultCurrency":"IDR","notes":"seed A"}' >/dev/null
    local client1
    client1=$(_id)
    _post_ok POST /api/clients '{"name":"Harness Beta LLC","email":"beta@example.test","phone":"+6281100002","address":"1 Beta Street","taxId":"TAX-B","defaultCurrency":"USD","notes":"seed B"}' >/dev/null
    local client2
    client2=$(_id)

    # ── projects: 1 (IDR), 2 (USD) ──
    _post_ok POST /api/projects "{\"clientId\":$client1,\"name\":\"Harness Project One\",\"status\":\"active\",\"price\":1000.00,\"hours\":10,\"currency\":\"IDR\",\"startedAt\":\"2026-09-01\",\"endedAt\":null}" >/dev/null
    local project1
    project1=$(_id)
    _post_ok POST /api/projects "{\"clientId\":$client2,\"name\":\"Harness Project Two\",\"status\":\"active\",\"price\":500.00,\"hours\":5,\"currency\":\"USD\",\"startedAt\":\"2026-09-05\",\"endedAt\":null}" >/dev/null
    local project2
    project2=$(_id)

    # ── invoices: 1 IDR (2 item, tax 11%), 2 USD (tax 0, lalu status sent) ──
    _post_ok POST /api/invoices "{\"clientId\":$client1,\"projectId\":$project1,\"currency\":\"IDR\",\"exchangeRate\":1,\"issuedAt\":\"2026-10-01\",\"dueDays\":14,\"taxRate\":0.11,\"notes\":\"seed invoice 1\",\"items\":[{\"description\":\"Design\",\"quantity\":2,\"unitPrice\":500.00},{\"description\":\"Dev\",\"quantity\":1,\"unitPrice\":1000.00}]}" >/dev/null
    local invoice1
    invoice1=$(_id)
    _post_ok POST /api/invoices "{\"clientId\":$client2,\"projectId\":$project2,\"currency\":\"USD\",\"exchangeRate\":16000,\"issuedAt\":\"2026-10-02\",\"dueDays\":30,\"taxRate\":0.00,\"notes\":\"seed invoice 2\",\"items\":[{\"description\":\"Consulting\",\"quantity\":5,\"unitPrice\":100.00}]}" >/dev/null
    local invoice2
    invoice2=$(_id)
    _post_ok PATCH "/api/invoices/$invoice2/status" '{"status":"sent"}' >/dev/null

    # ── payments: 1 IDR sebagian utk invoice 1, 2 USD sebagian utk invoice 2 ──
    _post_ok POST /api/payments "{\"invoiceId\":$invoice1,\"paidAt\":\"2026-10-05\",\"amount\":500.00,\"currency\":\"IDR\",\"exchangeRate\":1,\"method\":\"transfer\",\"note\":\"seed pay 1\"}" >/dev/null
    local payment1
    payment1=$(_id)
    _post_ok POST /api/payments "{\"invoiceId\":$invoice2,\"paidAt\":\"2026-10-06\",\"amount\":100.00,\"currency\":\"USD\",\"exchangeRate\":16000,\"method\":\"card\",\"note\":\"seed pay 2\"}" >/dev/null
    local payment2
    payment2=$(_id)

    # ── monitor push (untuk uji heartbeat) ──
    _post_ok POST /api/monitors '{"name":"Harness Heartbeat","url":"harness-heartbeat","kind":"push","intervalSec":300}' >/dev/null
    local push_monitor
    push_monitor=$(_id)

    # token push diambil dari endpoint statuses
    local push_token
    curl "${curl_common[@]}" -o "$tmp/statuses.json" "$base/api/monitors" || true
    push_token=$(jq -r --argjson mid "$push_monitor" '.[] | select(.id==$mid) | .pushToken' "$tmp/statuses.json")

    if [ -z "$push_token" ] || [ "$push_token" = "null" ]; then
        echo "seed: gagal mengambil pushToken monitor $push_monitor" >&2
        rm -rf "$tmp"
        return 1
    fi

    {
        printf 'CLIENT_ID=%s\n' "$client1"
        printf 'CLIENT2_ID=%s\n' "$client2"
        printf 'PROJECT_ID=%s\n' "$project1"
        printf 'PROJECT2_ID=%s\n' "$project2"
        printf 'INVOICE_ID=%s\n' "$invoice1"
        printf 'INVOICE2_ID=%s\n' "$invoice2"
        printf 'PAYMENT_ID=%s\n' "$payment1"
        printf 'PAYMENT2_ID=%s\n' "$payment2"
        printf 'PUSH_MONITOR_ID=%s\n' "$push_monitor"
        printf 'PUSH_TOKEN=%s\n' "$push_token"
    } > "$state"

    echo "seed: clients $client1,$client2 · projects $project1,$project2 · invoices $invoice1,$invoice2 · payments $payment1,$payment2 · monitor push $push_monitor"
    rm -rf "$tmp"
}

# ── mode berdiri sendiri ──
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    set -eo pipefail
    HERE=$(cd "$(dirname "$0")" && pwd)
    . "$HERE/lib.sh"
    BASE_URL="${1:-http://127.0.0.1:8499}"
    STATE_FILE="${2:-$HERE/state.env}"
    COOKIE_JAR="${COOKIE_JAR:-$HERE/.seed-cookies.txt}"
    rm -f "$COOKIE_JAR"
    seed_data "$BASE_URL" "$COOKIE_JAR" "$STATE_FILE"
    echo "state -> $STATE_FILE"
fi
