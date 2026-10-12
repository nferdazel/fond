# Keamanan — fond

`fond` adalah panel internal dengan data bisnis dan akses operasional server.
Perlakukan sebagai permukaan serangan setara produksi.

## Aturan

- **Repo privat.** Tidak ada secret di tracked files.
- **Bind `127.0.0.1`.** Hanya Caddy yang menghadap publik (`fond.qouver.com`, TLS).
- **Auth wajib. Single-owner.** Satu akun (owner) dibuat lewat bootstrap; belum ada
  endpoint/UI manajemen multi-user dan tak ada cek kepemilikan per-resource — semua
  data milik satu orang. Password di-hash (bcrypt); token sesi disimpan ter-hash (SHA-256).
- **Tidak expose** Podman socket atau Caddy admin ke jaringan.
- **Kredensial DB** hanya di server (`deploy/env/*.env`, mode 600).

## Dashboard server

Berjalan **tanpa** Podman socket dan **tanpa** `systemctl`. Metrik host dibaca
dari `/proc` (bind-mount read-only); status layanan dicek via health endpoint
publik; log dari direktori logs per-project (mount sempit, read-only). Socket
Podman hanya bila benar-benar butuh detail container — dan hanya read-only.

## Pelaporan

Temuan keamanan: jangan buka issue publik (repo privat). Catat langsung ke pemilik.
