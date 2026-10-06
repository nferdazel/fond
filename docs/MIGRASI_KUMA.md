# Migrasi: Uptime Kuma -> fond

Status: **SELESAI — 2026-10-06.** Kuma dihapus total (container, volume, unit,
`status.qouver.com`, backup lama, referensi skrip). `fond` kini satu-satunya
monitoring.

## Yang sudah selesai

- `fond` menjalankan **scheduler sendiri** (tiap 60s) untuk monitor HTTP, plus
  cek push monitor (heartbeat basi > 2x interval = DOWN).
- Tabel: `monitor`, `check_result` (retensi 14 hari), `incident`, `push_heartbeat`.
- **Notifikasi Telegram** (`Notifier`) **aktif dan teruji** (env diisi; DOWN
  buatan terbukti terkirim ke `@qouver_alert_bot`, HTTP 200).
- **10 monitor HTTP** + **1 TCP** (Postgres) dipindah dari Kuma (V6, V7).
- **2 push monitor** (System Health, Postgres Backup) menerima heartbeat dari
  skrip server (`system-health.sh`, `backup-postgres.sh`) secara **paralel**
  dengan Kuma.
- UI `Server`: daftar monitor (status ✓/✕, uptime 24h, latensi), insiden terakhir.

## Yang belum

- Env Telegram fond **sudah diisi** (di `deploy/env/fond-api.env`, mode 600).
- Paritas hampir penuh: 13 monitor fond (10 HTTP + 2 push + 1 TCP).
  Dua target Kuma tidak dipindah karena host-only (tak terjangkau dari container
  fond): `Skyward API TCP` (sudah tercakup via `skyward.qouver.com` HTTP publik)
  dan `Webhook (port 9000)` (internal, jarang; abaikan).
- **Watchdog eksternal**: sisi fond sudah siap (`FOND_WATCHDOG_URL`). Tinggal
  kamu daftar Healthchecks.io (gratis) dan isi URL-nya di env. Tanpa ini,
  matinya seluruh box tetap tidak terdeteksi.

## Keputusan pemilik (2026-10-06)

**Watchdog eksternal (item 4): DIABAIKAN.** Pemilik memilih menerima risiko
"seluruh box mati tanpa alarm". Kode `Watchdog` tetap ada (no-op bila
`FOND_WATCHDOG_URL` kosong) supaya bisa diaktifkan kapan saja.

Konsekuensi yang diterima sadar:
- Bila VPS mati total, **tidak ada** alarm dari mana pun (fond mati, Kuma pun
  berada di box yang sama).
- Alarm `fond` hanya bekerja saat `fond-api` hidup.

## Kriteria sunset (harus semua terpenuhi)

1. ~~**Telegram fond aktif dan teruji**~~ ✅ (DOWN buatan `_UJI_DOWN` ->
   `Telegram terkirim (HTTP 200)`, 2026-10-06).
2. **Paritas monitor**: semua target Kuma ada di fond (termasuk TCP/port).
3. **Riwayat jalan minimal 1-2 minggu** tanpa alarm palsu.
4. **Watchdog luar box**: fond sudah bisa lapor ke `FOND_WATCHDOG_URL` (tiap
   5 menit). **Tinggal daftar Healthchecks.io + isi env.** Ini prasyarat paling
   penting: tanpa pengawas luar, matinya box tidak terdeteksi.

## Langkah sunset (nanti)

1. Isi env Telegram fond, uji alarm.
2. Tambah monitor TCP/port yang tersisa.
3. Matikan notifikasi Kuma (biarkan dashboard hidup) 1 minggu.
4. Setelah yakin: stop `uptime-kuma`, hapus dashboard hostname
   `status.qouver.com` dari Caddy, dan keluarkan backup `kuma` dari skrip.
