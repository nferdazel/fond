# fond-api (Nim)

API `fond` (Nim). Backend sebelumnya (Quarkus/Java) dihapus saat cutover
2026-10-13; kontrak REST-nya tersimpan di `tests/golden/` dan tetap jadi patokan.
Yang dijaga bukan kesamaan kode, tetapi **kontrak REST**: bentuk badan, status,
content-type, dan nama field harus sama supaya `apps/web` tidak perlu diubah.

Aturan pola ada di [`AGENTS.md`](AGENTS.md) folder ini. Rencana migrasi, backlog,
dan rencana cutover/rollback ada di `NIM_PLAN.local.md` + `NIM_BACKLOG.local.md`
di akar worktree (gitignored — berkas lokal, tidak ikut di-commit).

## Prasyarat

- Nim 2.4+ (`nim --version`; dikembangkan dengan 2.4.0).
- libpq. Di macOS dari Homebrew bersifat keg-only, jadi `nim.cfg` menyetel rpath
  ke `/opt/homebrew/opt/libpq/lib` (hanya di macOS; di Linux libpq ada di jalur
  standar).
- OpenSSL, karena `config.nims` menyetel `-d:ssl` (probe HTTPS dashboard,
  notifier Telegram — keduanya memverifikasi sertifikat, jadi CA store wajib ada).
- Postgres lokal untuk test.

## Bangun dan jalankan

```sh
cd apps/api
nim c -d:release src/fond.nim      # keluaran build/fond (config.nims: outdir=build)

DB_HOST=/tmp DB_PORT=15433 DB_NAME=fond_dev DB_USER=fond_app DB_PASSWORD=fond_app \
FOND_PROFILE=dev FOND_AUTH_COOKIE_SECURE=false \
FOND_MIGRATIONS_DIR="$PWD/db/migration" \
PORT=8099 ./build/fond
```

`-d:ssl` tidak perlu ditulis — sudah dari `config.nims`. Migrasi dijalankan saat
start (hanya yang belum tercatat di `flyway_schema_history`); kalau
`FOND_MIGRATIONS_DIR` kosong, migrasi **dilewati** dan itu dicatat di log.

## Test

```sh
nimble test                                   # semua berkas tests/t*.nim
nim c -r --hints:off tests/t24_scheduler.nim  # satu berkas
```

Setiap berkas test punya DB sendiri, mereset skemanya, lalu membangun ulang dari
11 migrasi app ini (`db/migration/`). Daftar berkas ↔ DB ↔ port uji ada di `AGENTS.md` §9.

## Verifikasi kontrak (harness golden)

```sh
# DB baru (harness mem-bootstrap + seed sendiri), scheduler MATI
DB_HOST=/tmp DB_PORT=15433 DB_NAME=fond_baru DB_USER=fond_app DB_PASSWORD=fond_app \
FOND_PROFILE=prod FOND_AUTH_COOKIE_SECURE=false FOND_SCHEDULER_ENABLED=false \
FOND_MIGRATIONS_DIR="$PWD/db/migration" \
PORT=8098 ./build/fond &

cd tests/harness && ./diff.sh http://127.0.0.1:8098
```

Keluaran yang diharapkan: `dibandingkan: 54 entri golden, 0 beda`. Harness
membandingkan 35 endpoint terhadap respons Java yang sudah disimpan di
`tests/golden/`. Ini lapis verifikasi utama setiap kali inti HTTP atau rute
disentuh.

## Konfigurasi (semua env dibaca di `src/config.nim`)

| Variabel | Default | Guna |
|---|---|---|
| `FOND_PROFILE` / `QUARKUS_PROFILE` | `prod` | Profil aplikasi |
| `PORT` | `8099` | Port HTTP (sama seperti Java) |
| `DB_HOST` / `DB_PORT` / `DB_NAME` | `127.0.0.1` / `5432` / `fond` | Koneksi DB |
| `DB_USER` / `DB_PASSWORD` | `fond_app` / `__set_me__` | Sentinel `__set_me__` di profil prod = proses menolak jalan |
| `FOND_AUTH_COOKIE_SECURE` | true bila profil `prod` | Atribut `Secure` cookie sesi |
| `FOND_MIGRATIONS_DIR` | kosong | Direktori `V*.sql`; kosong = migrasi dilewati |
| `FOND_SERVER_SERVICES` | sama dengan `fond.server.services` Java | Daftar layanan dashboard (`nama=url,...`) |
| `FOND_SERVER_PROC_DIR` | `/host/proc` | Sumber metrik proses |
| `FOND_SERVER_HOST_ROOT` | `/host` | Sumber metrik disk |
| `FOND_SERVER_STREAM_SECONDS` | `3` | Interval bingkai SSE |
| `FOND_MONITOR_FAIL_THRESHOLD` | `2` | Jumlah kegagalan beruntun sebelum insiden dibuka |
| `FOND_MONITOR_STALE_SECONDS` | `300` | Ambang watchdog scheduler |
| `FOND_MONITOR_RETENTION_DAYS` | `14` | Retensi riwayat `check_result` |
| `FOND_SCHEDULER_ENABLED` / `QUARKUS_SCHEDULER_ENABLED` | `true` | Mematikan scheduler monitor (dipakai saat verifikasi golden) |
| `FOND_WATCHDOG_URL` | kosong | Dead man's switch; kosong = no-op |
| `FOND_TELEGRAM_BOT_TOKEN` / `FOND_TELEGRAM_CHAT_ID` | kosong | Alarm; kosong = notifikasi hanya dicatat di log |
| `FOND_ISSUER_NAME` / `_ADDRESS` / `_EMAIL` | kosong | Identitas penerbit di PDF; kosong = penanda jujur, bukan nama karangan |

## Image

Konteks build adalah **akar repo** (bukan folder ini), karena image harus ikut
membawa `apps/api/db/migration`:

```sh
docker build -f apps/api/Dockerfile -t localhost/fond-api:local .
```

Image multi-stage: stage build memakai tarball nim-2.4.0 resmi (sha256 diverifikasi) di atas
`debian:bookworm-slim`, stage runtime Debian slim untuk
runtime (`libpq5`, `libssl3`, `ca-certificates`), user `1001` sama seperti unit
quadlet, `ENTRYPOINT` bentuk exec supaya SIGTERM sampai ke proses.

## Penyimpangan yang disengaja (jangan dikira bug)

- Badan permintaan `Transfer-Encoding: chunked` tidak didukung → dijawab 411.
  POST tanpa `Content-Length` (badan kosong) tetap dijawab normal seperti Java.
- Resolusi DNS probe (`getAddrInfo`) berjalan **sinkron** di dalam event loop dan
  tidak bisa dibatasi `withTimeout` — resolver yang menggantung membekukan seluruh
  proses (HTTP + monitoring). Risiko diketahui dan diterima (butuh dependency
  resolver asinkron untuk memperbaikinya); kueri DB punya batas sendiri
  (`statement_timeout` 30 s), DNS tidak punya.
- `/q/health/ready` memeriksa koneksi DB dengan `SELECT 1` (parity pemeriksaan
  datasource Java) dan menjawab **503 DOWN** bila gagal. `/q/health/live` tetap
  konstan UP — itu yang dipakai health gate deploy. Bentuk badan DOWN tidak
  tercapture dari Java, jadi mengikuti bentuk UP (bukan parity byte-per-byte).
- PDF invoice: isi, label, dan tata letaknya mengikuti versi Java, tapi bukan
  byte-identik dengan OpenPDF (jarak baris, deskripsi sel panjang dipangkas `...`,
  tanpa kamus `/Info` + `/ID`).
- Scheduler monitor menjalankan putaran pertama langsung setelah start, sedangkan
  Java menunggu satu interval. Efeknya hanya status monitor lebih cepat terisi.
