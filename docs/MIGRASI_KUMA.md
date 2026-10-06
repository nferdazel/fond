# Migrasi: Uptime Kuma -> fond

Status: **BERTAHAP — Kuma masih berjalan (paralel).** Jangan matikan Kuma sampai
fond terbukti stabil (lihat "Kriteria sunset").

## Yang sudah selesai

- `fond` menjalankan **scheduler sendiri** (tiap 60s) untuk monitor HTTP, plus
  cek push monitor (heartbeat basi > 2x interval = DOWN).
- Tabel: `monitor`, `check_result` (retensi 14 hari), `incident`, `push_heartbeat`.
- **Notifikasi Telegram** (`Notifier`) saat DOWN/UP (aktif bila env Telegram diisi).
- **10 monitor HTTP** dipindah dari Kuma (migrasi V6, URL publik).
- **2 push monitor** (System Health, Postgres Backup) menerima heartbeat dari
  skrip server (`system-health.sh`, `backup-postgres.sh`) secara **paralel**
  dengan Kuma.
- UI `Server`: daftar monitor (status ✓/✕, uptime 24h, latensi), insiden terakhir.

## Yang belum

- **Env Telegram di fond** (`FOND_TELEGRAM_BOT_TOKEN`, `FOND_TELEGRAM_CHAT_ID`)
  belum diisi -> alarm saat ini hanya ke log. Kuma masih yang kirim Telegram.
- Kuma masih memantau 11 HTTP/TCP + 2 push; fond baru 10 HTTP + 2 push.
  Monitor Kuma yang belum dipindah: `Postgres TCP`, `Skyward API TCP`,
  `Webhook (port 9000)` (cek port, bukan HTTP).

## Kriteria sunset (harus semua terpenuhi)

1. **Telegram fond aktif dan teruji** (matikan notif Kuma sementara, uji 1 DOWN
   buatan -> Telegram masuk dari fond).
2. **Paritas monitor**: semua target Kuma ada di fond (termasuk TCP/port).
3. **Riwayat jalan minimal 1-2 minggu** tanpa alarm palsu.
4. **Watchdog luar box**: kalau server utama mati total, fond tidak bisa alarm
   (satu box dengan yang dipantau). Butuh pengawas dari luar (mis.
   Healthchecks.io gratis) atau VPS kedua. **Ini prasyarat paling penting.**

## Langkah sunset (nanti)

1. Isi env Telegram fond, uji alarm.
2. Tambah monitor TCP/port yang tersisa.
3. Matikan notifikasi Kuma (biarkan dashboard hidup) 1 minggu.
4. Setelah yakin: stop `uptime-kuma`, hapus dashboard hostname
   `status.qouver.com` dari Caddy, dan keluarkan backup `kuma` dari skrip.
