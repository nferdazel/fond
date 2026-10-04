# Keamanan — fond

`fond` adalah panel internal dengan data bisnis dan akses operasional server.
Perlakukan sebagai permukaan serangan setara produksi.

## Aturan

- **Repo privat.** Tidak ada secret di tracked files.
- **Bind `127.0.0.1`.** Hanya Caddy yang menghadap publik (`fond.qouver.com`, TLS).
- **Auth wajib.** Multi-user; owner = admin. Password di-hash (Argon2/bcrypt).
- **Tidak expose** Podman socket atau Caddy admin ke jaringan.
- **Kredensial DB** hanya di server (`deploy/env/*.env`, mode 600).

## Dashboard server

Mulai **tanpa** Podman socket. Status diambil dari health endpoint, API Uptime Kuma,
`systemctl --user`, dan log deploy. Socket hanya bila benar-benar butuh detail
container — dan hanya read-only (lihat `PLAN_FOND.md` §5.3).

## Pelaporan

Temuan keamanan: jangan buka issue publik (repo privat). Catat langsung ke pemilik.
