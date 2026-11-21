# Harness golden capture + diff

Harness ini adalah **lapisan verifikasi L2** (lihat `NIM_PLAN.local.md` §4): ambil
respons app untuk semua endpoint, simpan sebagai *golden*, lalu bandingkan
dengan respons binary yang sedang jalan. Tujuannya: porting punya acceptance test
otomatis — bukan "kelihatannya benar".

**Sumber golden sekarang binary Nim**, bukan app Java: app Java dihapus saat
cutover 2026-10-13, jadi golden berfungsi sebagai baseline regresi. Entri yang
menyimpang karena **seed** (bukan bentuk respons) diperbarui dengan capture ulang
terhadap binary sekarang di DB kosong — jangan disunting tangan.

Dua jebakan yang dulu membuat gate ini tidak mungkin lulus:

- Seed monitor bergerak mengikuti migrasi (`V12`/`V14` rename dan hapus baris).
  Kalau migrasi baru mengubah seed lagi, capture ulang — diff akan gagal keras
  dengan `body beda` di `monitors_*`, bukan diam-diam lulus.
- `server_status` memuat daftar `FOND_SERVER_SERVICES`. Golden mengikuti **nilai
  bawaan kode**; bila env itu diisi berbeda saat diff, hasilnya beda dan itu
  memang informasi (konfigurasi deploy berbeda dari bawaan), bukan golden basi.

```
tests/harness/   skrip
tests/golden/    hasil capture (satu .json + satu .meta per endpoint/status)
```

## Isi

| Berkas | Fungsi |
|---|---|
| `capture.sh` | Ambil respons app → `tests/golden/<nama>.<status>.json` + `.meta` + `order.txt` |
| `diff.sh` | Bandingkan golden vs app yang sedang jalan (atau vs direktori lain) |
| `seed.sh` | Ciptakan data uji lewat API (klien/project/invoice/payment/monitor) |
| `lib.sh` | Helper bersama + urutan request (`run_sequence`) + perbandingan |
| `normalize.jq` / `normalize.py` | Normalisasi body sebelum dibandingkan (jq, fallback python3) |

Format nama: `<nama>.<status>.json` (mis. `clients_get.200.json`). `<nama>` tanpa
titik; status HTTP jadi bagian nama agar beda status terdeteksi.

`.meta` memuat definisi request **dan** respons:

```
name=clients_get
method=GET
path=/api/clients/1
auth=session            # session | save | none
body=
status=200
content_type=application/json;charset=UTF-8
set_cookie=             # nilai token diganti <token>
```

Perbandingan memakai baris respons (`status`, `content_type`, `set_cookie`);
baris request hanya informasi (diff menjalankan ulang `run_sequence` sendiri).

## Prasyarat

- `curl`, `jq` (fallback `python3` kalau `jq` tidak ada).
- App jalan di port alt dengan **DB uji** (`fond_baru`) — **JANGAN** DB produksi
  (`fond`) dan **JANGAN** kredensial produksi. Lihat "Menjalankan app" di bawah.
- DB target **KOSONG/fresh**: `capture.sh`/`diff.sh` mem-bootstrap owner pertama
  dan seed sendiri. Urutan seed menghasilkan id deterministik (1,2,...). Dijalankan
  dua kali di DB yang sama, seed gagal keras (`409`) — memang, bukan lulus diam-diam.

## Menjalankan app (di VPS, container terpisah)

Contoh perintah untuk binary Nim: DB uji dari nol, scheduler mati, lalu app di
port alt. Ganti `<DB_PASSWORD>` dengan nilai `DB_PASSWORD` dari
`/srv/qouver/apps/fond/env/fond-api.env` — **jangan** salin token Telegram
(biar notifier no-op).

```sh
# DB uji: buat dari nol
podman exec qouver-postgres psql -U qouver -c "DROP DATABASE IF EXISTS fond_baru;"
podman exec qouver-postgres psql -U qouver -c "CREATE DATABASE fond_baru OWNER fond_app;"

cat > /tmp/harness.env <<EOF
DB_HOST=qouver-postgres
DB_PORT=5432
DB_USER=fond_app
DB_PASSWORD=<DB_PASSWORD>
DB_NAME=fond_baru
FOND_PROFILE=prod
FOND_AUTH_COOKIE_SECURE=false
FOND_SCHEDULER_ENABLED=false
FOND_MIGRATIONS_DIR=/app/db/migration
EOF

podman rm -f fond-api-harness 2>/dev/null || true
podman run -d --name fond-api-harness --network qouver \
  -p 127.0.0.1:8499:8099 --env-file /tmp/harness.env localhost/fond-api:local
```

Dua env override itu **wajib**, keduanya diverifikasi:

- `FOND_AUTH_COOKIE_SECURE=false` — profil `prod` menyetel `fond.auth.cookie.secure=true`;
  lewat http curl tidak akan mengirim cookie `Secure` balik. Dengan override,
  `Set-Cookie` jadi `fond_session=<token>;Version=1;Path=/;Max-Age=1209600;HttpOnly;SameSite=Strict`
  (**tanpa** `Secure`) — `capture.sh` memperingatkan bila atribut `Secure` ada.
- `FOND_SCHEDULER_ENABLED=false` — mematikan scheduler monitor (log:
  `monitor: scheduler dimatikan`). Tanpa ini, scheduler mengecek monitor tiap
  60 dtk dan mengubah `check_result`/`incident`, sehingga `GET /api/monitors` dan
  `/incidents` tidak stabil. Kontrak REST monitor tetap ter-capture.

`FOND_SERVER_SERVICES` **tidak** perlu diisi: golden `server_status` mengikuti
nilai bawaan kode (`fond,sds,cbs,qouver`). Isi env itu hanya bila kamu memang
ingin membandingkan daftar layanan yang berbeda.

## Capture

```sh
# default base-url http://127.0.0.1:8499, out-dir tests/golden
tests/harness/capture.sh
# eksplisit
tests/harness/capture.sh http://127.0.0.1:8499 /path/ke/golden
```

`capture.sh` menghapus isi out-dir dulu, lalu menjalankan `run_sequence`:
bootstrap owner, login, seed, semua endpoint terjaga, mutasi, heartbeat, logout.

## Diff (untuk Nim)

Cara yang dipakai sehari-hari dan di CI (dari akar repo) — tidak perlu DB atau env
manual; perintah ini me-reset DB harness, menyalakan binary, lalu mematikannya:

```sh
./task diff --fresh
```

Override `FOND_HARNESS_DB_NAME`, `_DB_USER`, `_DB_PASSWORD`, `_DB_HOST`, `_DB_PORT`,
`_PORT` bila bawaannya tidak cocok; `FOND_HARNESS_PSQL` bila `psql` harus dijalankan
lewat container (mis. `docker exec -i pg18 psql -U postgres`) atau dengan superuser
lain. CI menjalankan perintah yang sama di job `contract`.

Harness mentah, kalau app-nya memang sudah jalan:

```sh
# live: replay ke base-url, syarat DB target fresh (skrip bootstrap + seed sendiri)
tests/harness/diff.sh http://127.0.0.1:8499

# offline: bandingkan golden vs direktori capture lain
tests/harness/diff.sh --actual-dir /tmp/actual --golden tests/golden
```

Exit: `0` semua sama · `1` ada beda (beda dicetak) · `2` error setup.

## Seed berdiri sendiri

```sh
# login sendiri (butuh owner sudah di-bootstrap), tulis state ke state.env
tests/harness/seed.sh http://127.0.0.1:8499 state.env
```

Kredensial akun uji bisa di-override env: `HARNESS_USER`, `HARNESS_PASSWORD`
(default `harness` / `harness-secret`).

## Normalisasi (field volatile)

Body dinormalisasi sebelum dibandingkan (`normalize.jq`): kunci objek diurutkan
(`jq -S`), array dibiarkan (urutan list bagian kontrak), dan field yang memang
berubah antar-jalan diganti placeholder:

| Field | Placeholder | Alasan |
|---|---|---|
| `id`, `clientId`, `projectId`, `invoiceId`, `monitorId`, `sortOrder` | `<id>` | ditentukan urutan seed/DB |
| `createdAt`, `updatedAt`, `checkedAt`, `at`, `lastSeenAt` | `<ts>` | `now()` |
| `load1/5/15`, `memTotalKb`, `memAvailableKb`, `diskTotalBytes`, `diskFreeBytes`, `latencyMs`, `millis`, `uptime24h` | `<num>` | metrik host/durasi |
| `statusCode` | `<code>` | hasil probe jaringan |
| `up`, `overdue` | `<bool>` | probe jaringan / turunan waktu |
| `pushToken` + nilai cookie | `<token>` | nilai acak |
| di dalam objek ServiceHealth (`punya "millis"`): `status`, `millis`, `up` | `<num>`/`<bool>` | probe jaringan |

`overdue` dinormalisasi karena bergantung tanggal sekarang (golden lama bisa
"basi"); parity `overdue` diuji terpisah lewat vektor math (N16), bukan golden.

## Yang sengaja TIDAK dicakup

- **`GET /api/invoices/{id}/pdf`** — respons **biner** PDF. Diff byte-per-byte PDF
  tidak bermakna (metadata/objek PDF bisa beda antar implementasi) dan
  mengubahnya jadi JSON juga tak sah. PDF diuji terpisah (N18): validitas + isi +
  jumlah halaman.
- **`GET /api/server/stream` (SSE)** — `text/event-stream` tak pernah selesai;
  `curl` akan menggantung sampai timeout. Diuji terpisah (N21): stream hidup > 60 dtk,
  >1 klien menerima data sama.
- **`/q/health/*`, `/q/openapi`** — bukan bagian 37 endpoint kontrak REST
  (ditangani N03/health gate).

Endpoint lain: **37 endpoint**, semua ter-capture kecuali 2 di atas → **35 endpoint
dalam 54 berkas golden** (tiap endpoint bisa punya beberapa status: 200/201/204/400/401/404/409).

## Determinisme

Golden hanya stabil bila dijalankan dari **DB fresh** dengan urutan yang sama:

- id klien=1,2 · project=1,2 · invoice=1,2 · payment=1,2 · monitor push=16 (13 monitor
  dari migrasi V6/V7/V12 dengan id 1..16 — ada yang dihapus — lalu seed menambah satu, id 16).
- Nomor invoice: `INV-<tahun>-<seq>` dengan seq = `MAX(...)+1` (deterministik).
- Waktu: `createdAt`/`checkedAt` volatile → dinormalisasi.
- `server_status.200` berisi daftar `FOND_SERVER_SERVICES` **bawaan**; jangan
  menyalakan `skyward` (atau layanan lain) saat menjalankan harness, atau entri
  tambahan itu muncul sebagai beda yang bukan perubahan kontrak.

## Golden di-capture ulang (2026-11-21)

Golden aslinya capture dari app **Java**, yang sudah dihapus saat cutover
2026-10-13. Tiga berkas (`monitors_raw.200`, `monitors_statuses.200`,
`server_status.200`) masih memuat entri yang migrasi kemudian ubah: `V12`
mengganti nama CBS→KRAN dan menghapus `Qouver WWW`, `V14` menghapus `Skyward`,
dan `FOND_SERVER_SERVICES` bawaannya tidak menyertakan `skyward`. Akibatnya
`dibandingkan: 54 entri golden, 0 beda` **tidak mungkin dicapai** di DB fresh,
sehingga gate kontrak yang didokumentasikan di `CONTRIBUTING.md` dan
`apps/api/AGENTS.md` §9 diabaikan orang.

Ketiga berkas itu di-capture ulang dari biner Nim ini pada DB fresh dengan
scheduler mati; 51 berkas lain tidak disentuh dan masih harus sama persis.
Arti gate-nya sekarang: **regresi terhadap perilaku Nim yang berlaku**, bukan
lagi parity terhadap Java untuk dua endpoint monitor dan satu endpoint server
(keduanya sudah lama berbeda karena migrasi).


## Bukti harness bisa gagal

1. **Live, app identik** (`diff.sh http://127.0.0.1:8499`, DB di-reset fresh dulu):
   `dibandingkan: 54 entri golden, 0 beda` → exit `0`.
2. **Sengaja dirusak** (`diff.sh --actual-dir <salinan golden diubah>`):
   mengubah `clients_get` (nama), `content_type` di meta, dan `total` invoice →
   `3 beda` → exit `1`, bedanya tampil via `diff -u`. (Status yang diubah, mis.
   rename `*.200.*` → `*.500.*`, dilaporkan `status beda`.)

## Catatan operasional

- **Jangan** jalankan terhadap DB/kredensial produksi.
- Bersihkan container setelah selesai: `podman rm -f fond-api-harness`;
  DB `fond_nim` **sengaja dibiarkan** untuk pemakaian berikutnya.
- Hapus `/tmp/harness.env` (memuat DB_PASSWORD) setelah selesai.
