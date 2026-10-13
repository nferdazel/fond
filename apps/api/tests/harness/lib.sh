#!/usr/bin/env bash
# lib.sh — helper bersama untuk harness golden capture + diff.
#
# Dipakai oleh capture.sh (menulis tests/golden) dan diff.sh (membandingkan).
# Sengaja kompatibel bash 3.2 (macOS bawaan): tanpa array asosiatif, tanpa
# `mapfile`, tanpa `${var,,}`.
#
# Kontrak: semua request dijalankan BERURUTAN oleh run_sequence(), sehingga
# capture dan diff memakai urutan + state yang sama. Perubahan state (bootstrap,
# seed, mutasi) harus deterministik dari DB kosong.

# ── Kredensial akun uji (JANGAN pakai kredensial produksi) ──
HARNESS_USER="${HARNESS_USER:-harness}"
HARNESS_PASSWORD="${HARNESS_PASSWORD:-harness-secret}"
HARNESS_DISPLAY="${HARNESS_DISPLAY:-Harness Owner}"
HARNESS_EMAIL="${HARNESS_EMAIL:-harness@example.test}"

BOOTSTRAP_BODY="{\"username\":\"$HARNESS_USER\",\"displayName\":\"$HARNESS_DISPLAY\",\"email\":\"$HARNESS_EMAIL\",\"password\":\"$HARNESS_PASSWORD\"}"
LOGIN_BODY="{\"username\":\"$HARNESS_USER\",\"password\":\"$HARNESS_PASSWORD\"}"
LOGIN_BAD_BODY="{\"username\":\"$HARNESS_USER\",\"password\":\"wrong-password\"}"

# ── util ──

# header_get FILE NAME — nilai header (case-insensitive), boleh kosong. Selalu exit 0.
header_get() {
    grep -i "^$2:" "$1" 2>/dev/null | sed -E 's/^[^:]*:[[:space:]]*//' | tr -d '\r' || true
}

# json_get FILE JQ-FILTER — ambil nilai dari body JSON.
json_get() {
    jq -r "$2" "$1"
}

# record NAME METHOD PATH MODE [BODY] — jalankan satu request, tulis golden entry.
#   MODE: session = kirim + simpan cookie sesi (endpoint terproteksi)
#         save    = jangan kirim, tapi simpan Set-Cookie ke jar sesi (login)
#         none    = jangan kirim, buang Set-Cookie (endpoint publik/tanpa login)
#   Menulis: $OUT/NAME.STATUS.json + .meta, dan menambah NAME.STATUS ke order.txt.
#   BODY non-kosong → Content-Type: application/json.
#   Body terakhir selalu disalin ke $TMP/last.json untuk mengekstrak id.
record() {
    local name="$1" method="$2" path="$3" mode="$4" body="${5:-}"
    local hdr="$TMP/$name.hdr" out="$TMP/$name.body"
    local args status ct cookie

    args=(-sS -o "$out" -D "$hdr" -w '%{http_code}' --max-time 30 -X "$method")
    case "$mode" in
        session) args+=(-b "$COOKIE_JAR" -c "$COOKIE_JAR") ;;
        save) args+=(-b "$EMPTY_JAR" -c "$COOKIE_JAR") ;;
        none) args+=(-b "$EMPTY_JAR" -c "$SCRATCH_JAR") ;;
        *)
            echo "record: MODE tidak dikenal '$mode'" >&2
            return 2
            ;;
    esac
    if [ -n "$body" ]; then
        args+=(-H 'Content-Type: application/json' --data-raw "$body")
    fi

    status=$(curl "${args[@]}" "$BASE_URL$path")

    ct=$(header_get "$hdr" content-type | head -n1)
    cookie=$(header_get "$hdr" set-cookie | sed -E 's/^([^=]+=)[^;]*/\1<token>/' | paste -sd'|' -)

    rm -f "$OUT/$name".*.json "$OUT/$name".*.meta
    cp "$out" "$OUT/$name.$status.json"
    {
        printf 'name=%s\n' "$name"
        printf 'method=%s\n' "$method"
        printf 'path=%s\n' "$path"
        printf 'auth=%s\n' "$mode"
        printf 'body=%s\n' "$body"
        printf 'status=%s\n' "$status"
        printf 'content_type=%s\n' "$ct"
        printf 'set_cookie=%s\n' "$cookie"
    } > "$OUT/$name.$status.meta"
    printf '%s\n' "$name.$status" >> "$ORDER_FILE"
    cp "$out" "$TMP/last.json"

    printf '  %-38s %s %s -> %s\n' "$name" "$method" "$path" "$status"
}

# normalize_file IN OUT — normalisasi JSON: mask field volatile + urutkan kunci.
# Prefer jq, fallback python3. Kegagalan normalisasi DILAPORKAN dan menghentikan
# alur (exit non-nol): berkas mentah belum ternormalisasi, jadi membandingkannya
# akan menghasilkan kesimpulan palsu alih-alih kegagalan yang terlihat.
normalize_file() {
    local in="$1" out="$2" err
    err=$(mktemp)
    if command -v jq >/dev/null 2>&1; then
        if jq -S -f "$HERE/normalize.jq" "$in" >"$out" 2>"$err"; then
            rm -f "$err"
            return 0
        fi
        echo "normalize_file: jq GAGAL menormalkan '$in' (berkas mentah tidak dipakai)" >&2
        sed 's/^/  jq: /' "$err" >&2 || true
        rm -f "$err"
        return 1
    fi
    if python3 "$HERE/normalize.py" "$in" >"$out" 2>"$err"; then
        rm -f "$err"
        return 0
    fi
    echo "normalize_file: python3 GAGAL menormalkan '$in' (berkas mentah tidak dipakai)" >&2
    sed 's/^/  py: /' "$err" >&2 || true
    rm -f "$err"
    return 1
}

# meta_response_lines FILE — baris meta yang dibandingkan (respons, bukan request).
meta_response_lines() {
    grep -E '^(status|content_type|set_cookie)=' "$1" || true
}

# ── urutan request lengkap (dipakai capture & diff) ──

run_sequence() {
    mkdir -p "$OUT"
    : > "$ORDER_FILE"
    rm -f "$COOKIE_JAR"
    EMPTY_JAR="$TMP/empty-cookies.txt"
    SCRATCH_JAR="$TMP/scratch-cookies.txt"
    : > "$EMPTY_JAR"

    echo "== publik / auth =="
    record ping GET /api/ping none
    record auth_bootstrap_status_before GET /api/auth/bootstrap none
    record auth_me_unauth GET /api/auth/me none
    record auth_login_bad POST /api/auth/login none "$LOGIN_BAD_BODY"
    record auth_bootstrap_post POST /api/auth/bootstrap none "$BOOTSTRAP_BODY"
    record auth_bootstrap_status_after GET /api/auth/bootstrap none
    record auth_bootstrap_conflict POST /api/auth/bootstrap none "$BOOTSTRAP_BODY"
    record auth_login POST /api/auth/login save "$LOGIN_BODY"
    record auth_me GET /api/auth/me session

    echo "== seed data uji =="
    seed_data "$BASE_URL" "$COOKIE_JAR" "$STATE_FILE"
    # shellcheck disable=SC1090
    . "$STATE_FILE"

    echo "== tanpa login -> 401 =="
    record clients_list_unauth GET /api/clients none
    record projects_list_unauth GET /api/projects none
    record invoices_list_unauth GET /api/invoices none
    record payments_list_unauth GET /api/payments none
    record summary_unauth GET /api/summary none
    record server_status_unauth GET /api/server/status none
    record monitors_unauth GET /api/monitors none

    echo "== baca (login) =="
    record clients_list GET /api/clients session
    record clients_get GET "/api/clients/$CLIENT_ID" session
    record clients_get_missing GET /api/clients/999999 session
    record projects_list GET /api/projects session
    record projects_list_filtered GET "/api/projects?clientId=$CLIENT_ID" session
    record projects_get GET "/api/projects/$PROJECT_ID" session
    record projects_get_missing GET /api/projects/999999 session
    record invoices_list GET /api/invoices session
    record invoices_get GET "/api/invoices/$INVOICE_ID" session
    record invoices_get_missing GET /api/invoices/999999 session
    record payments_list GET /api/payments session
    record payments_list_by_invoice GET "/api/payments?invoiceId=$INVOICE_ID" session
    record summary GET /api/summary session
    record server_status GET /api/server/status session
    record monitors_statuses GET /api/monitors session
    record monitors_raw GET /api/monitors/raw session
    record monitors_incidents GET /api/monitors/incidents session

    echo "== mutasi clients =="
    record clients_create POST /api/clients session \
        '{"name":"Harness Throwaway","email":"throwaway@example.test","phone":"+62000","address":"Jl. Uji 1","taxId":"NPWP-X","defaultCurrency":"IDR","notes":"dibuat harness"}'
    NEW_CLIENT_ID=$(json_get "$TMP/last.json" '.id')
    record clients_update PUT "/api/clients/$NEW_CLIENT_ID" session \
        '{"name":"Harness Throwaway (ubah)","email":"throwaway2@example.test","phone":"+62001","address":"Jl. Uji 2","taxId":"NPWP-Y","defaultCurrency":"USD","notes":"diubah harness"}'
    record clients_delete DELETE "/api/clients/$NEW_CLIENT_ID" session

    echo "== mutasi projects =="
    record projects_create POST /api/projects session \
        "{\"clientId\":$CLIENT_ID,\"name\":\"Harness Project Throwaway\",\"status\":\"active\",\"price\":1234.56,\"hours\":10.5,\"currency\":\"IDR\",\"startedAt\":\"2026-10-03\",\"endedAt\":\"2026-11-03\"}"
    NEW_PROJECT_ID=$(json_get "$TMP/last.json" '.id')
    record projects_update PUT "/api/projects/$NEW_PROJECT_ID" session \
        "{\"clientId\":$CLIENT_ID,\"name\":\"Harness Project Throwaway (ubah)\",\"status\":\"paused\",\"price\":999.00,\"hours\":4.25,\"currency\":\"USD\",\"startedAt\":\"2026-10-04\",\"endedAt\":null}"
    record projects_delete DELETE "/api/projects/$NEW_PROJECT_ID" session

    echo "== mutasi invoices =="
    record invoices_create POST /api/invoices session \
        "{\"clientId\":$CLIENT_ID,\"projectId\":$PROJECT_ID,\"currency\":\"IDR\",\"exchangeRate\":1,\"issuedAt\":\"2026-10-03\",\"dueDays\":10,\"taxRate\":0.05,\"notes\":\"harness\",\"items\":[{\"description\":\"Extra\",\"quantity\":1,\"unitPrice\":100.00}]}"
    NEW_INVOICE_ID=$(json_get "$TMP/last.json" '.id')
    record invoices_update PUT "/api/invoices/$NEW_INVOICE_ID" session \
        "{\"clientId\":$CLIENT_ID,\"projectId\":$PROJECT_ID,\"currency\":\"IDR\",\"exchangeRate\":1,\"issuedAt\":\"2026-10-03\",\"dueDays\":20,\"taxRate\":0.11,\"notes\":\"harness ubah\",\"items\":[{\"description\":\"Extra 2\",\"quantity\":2,\"unitPrice\":150.00}]}"
    record invoices_patch_status PATCH "/api/invoices/$NEW_INVOICE_ID/status" session '{"status":"sent"}'
    record invoices_patch_status_invalid PATCH "/api/invoices/$NEW_INVOICE_ID/status" session '{"status":"bogus"}'
    record invoices_delete DELETE "/api/invoices/$NEW_INVOICE_ID" session

    echo "== mutasi payments =="
    record payments_create POST /api/payments session \
        "{\"invoiceId\":$INVOICE_ID,\"paidAt\":\"2026-10-06\",\"amount\":100.00,\"currency\":\"IDR\",\"exchangeRate\":1,\"method\":\"transfer\",\"note\":\"harness\"}"
    NEW_PAYMENT_ID=$(json_get "$TMP/last.json" '.id')
    record payments_update PUT "/api/payments/$NEW_PAYMENT_ID" session \
        "{\"invoiceId\":$INVOICE_ID,\"paidAt\":\"2026-10-07\",\"amount\":50.00,\"currency\":\"IDR\",\"exchangeRate\":1,\"method\":\"cash\",\"note\":\"harness ubah\"}"
    record payments_delete DELETE "/api/payments/$NEW_PAYMENT_ID" session

    echo "== mutasi monitors =="
    record monitors_create POST /api/monitors session \
        '{"name":"Harness Probe Throwaway","url":"https://example.test/health","kind":"http","intervalSec":300}'
    NEW_MONITOR_ID=$(json_get "$TMP/last.json" '.id')
    record monitors_set_active PUT "/api/monitors/$NEW_MONITOR_ID/active" session '{"active":false}'
    record monitors_delete DELETE "/api/monitors/$NEW_MONITOR_ID" session

    echo "== heartbeat push =="
    record monitor_heartbeat POST "/api/monitor-heartbeat/$PUSH_TOKEN" none
    record monitor_heartbeat_bad POST "/api/monitor-heartbeat/token-tidak-dikenal-xyz" none

    echo "== logout =="
    record auth_logout POST /api/auth/logout session
    record auth_me_after_logout GET /api/auth/me session
}

# compare_dirs EXPECTED ACTUAL — bandingkan dua direktori golden.
# Exit 1 bila ada beda; tampilkan bedanya (unified diff body).
compare_dirs() {
    local expected="$1" actual="$2"
    local fails=0 total=0 base gjson ameta ajson name alt status_alt
    local cmpdir="$TMP/cmp"

    mkdir -p "$cmpdir"

    if [ ! -d "$expected" ]; then
        echo "FATAL: direktori golden '$expected' tidak ada" >&2
        return 2
    fi
    if [ ! -d "$actual" ]; then
        echo "FATAL: direktori aktual '$actual' tidak ada" >&2
        return 2
    fi

    for gmeta in "$expected"/*.meta; do
        [ -e "$gmeta" ] || continue
        total=$((total + 1))
        base=$(basename "$gmeta" .meta)      # name.status
        name=${base%.*}                      # name
        gjson="$expected/$base.json"
        ameta="$actual/$base.meta"
        ajson="$actual/$base.json"

        if [ ! -f "$ajson" ] || [ ! -f "$ameta" ]; then
            alt=$(ls "$actual/$name".*.json 2>/dev/null | head -n1 || true)
            if [ -n "$alt" ]; then
                status_alt=$(basename "$alt" .json)
                echo "FAIL $base: status beda — aktual '$status_alt'" >&2
            else
                echo "FAIL $base: tidak ada padanan di aktual" >&2
            fi
            fails=$((fails + 1))
            continue
        fi

        # meta respons
        if ! diff <(meta_response_lines "$gmeta") <(meta_response_lines "$ameta") >/dev/null 2>&1; then
            echo "FAIL $base: meta respons beda" >&2
            diff <(meta_response_lines "$gmeta") <(meta_response_lines "$ameta") >&2 || true
            fails=$((fails + 1))
        fi

        # body ternormalisasi
        normalize_file "$gjson" "$cmpdir/g.json"
        normalize_file "$ajson" "$cmpdir/a.json"
        if ! diff -u "$cmpdir/g.json" "$cmpdir/a.json" >/dev/null 2>&1; then
            echo "FAIL $base: body beda" >&2
            diff -u "$cmpdir/g.json" "$cmpdir/a.json" >&2 || true
            fails=$((fails + 1))
        fi
    done

    # file aktual tak terduga
    for ameta in "$actual"/*.meta; do
        [ -e "$ameta" ] || continue
        base=$(basename "$ameta" .meta)
        if [ ! -f "$expected/$base.meta" ]; then
            echo "FAIL $base: ada di aktual, tidak ada di golden" >&2
            fails=$((fails + 1))
        fi
    done

    echo ""
    echo "dibandingkan: $total entri golden, $fails beda"
    [ "$fails" -eq 0 ]
}
