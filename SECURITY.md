# Keamanan: fond

`fond` adalah panel internal dengan data bisnis dan akses operasional server.
Perlakukan sebagai permukaan serangan setara produksi.

## Aturan

- **Repo privat.** Tidak ada secret di tracked files.
- **Bind `127.0.0.1`.** Hanya Caddy yang menghadap publik (`fond.qouver.com`, TLS).
- **Auth wajib. Single-owner.** Satu akun (owner) dibuat lewat bootstrap; belum ada
  endpoint/UI manajemen multi-user dan tak ada cek kepemilikan per-resource; semua
  data milik satu orang. Password di-hash (bcrypt cost 12, hash lama di-rehash saat
  login); token sesi disimpan ter-hash (SHA-256). Faktor kedua TOTP opsional lewat
  `FOND_TOTP_SECRET` (kosong = mati). Password bootstrap minimal 12 karakter dan
  menolak daftar kata lemah; login tidak divalidasi ulang.
- **Tidak expose** Podman socket atau Caddy admin ke jaringan.
- **Kredensial DB** hanya di server (`deploy/env/*.env`, mode 600).

## Dashboard server

Berjalan **tanpa** Podman socket dan **tanpa** `systemctl`. Root host di-mount
**read-only** di `/host`: metrik `/proc` host dibaca dari `/host/proc`
(`fond.server.proc-dir`) dan disk host dari `/host` (`fond.server.host-root`).
Container API diperkuat `User=1001` + `DropCapability=ALL` + `NoNewPrivileges=true`.
Status layanan dicek via health endpoint publik; log dari direktori logs
per-project (mount sempit, read-only). Socket Podman hanya bila benar-benar butuh
detail container, dan hanya read-only.

## Webhook deploy

Webhook memicu `ops/scripts/deploy-vps.sh` hanya untuk `ref = refs/heads/main`
(fail-closed; ref lain = skip). Hook `fond` memakai `payload-hmac-sha256` dengan
header `X-Hub-Signature-256`; secret hanya ada di server. Deploy diakhiri health
gate (`/q/health/ready`, yang menjalankan `SELECT 1`), gagal sehat membuat deploy
berhenti, bukan "sukses palsu". Deploy yang membawa migrasi juga men-dump DB dulu
dan dibatalkan bila dump tidak terbaca.

## Pelaporan

Temuan keamanan: jangan buka issue publik (repo privat). Catat langsung ke pemilik.
