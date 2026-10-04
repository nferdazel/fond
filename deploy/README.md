# Deploy — fond

Kontrak deploy fond. **Repo GitHub belum ada** saat dokumen ini ditulis; langkah
di bawah adalah yang perlu dilakukan saat setup server nanti.

## Ringkasan jalur

| Komponen | Dibangun di | Di-roll oleh |
|---|---|---|
| **API** (`fond-api`) | CI (GitHub Actions, Dockerfile native) | job `deploy-api` (SSH) setelah image ter-push |
| **Web** (statis) | VPS (webhook, `npm run build`) | `deploy-vps.sh` |

Kenapa dipisah: webhook GitHub terpicu **saat push**, sebelum image native
selesai dibangun. Lihat `../ARCHITECTURE.md`.

## Berkas

| Berkas | Fungsi |
|---|---|
| `deploy-vps.sh` | Deploy web (dipanggil webhook). Ref-guard `main`. |
| `webhook.json` | Manifest webhook (placeholder secret; nilai asli hanya di server). |
| `fond-api.container` | Unit quadlet API. Salin ke `~/.config/containers/systemd/`. |
| `env/fond-api.env.example` | Contoh env. Salin ke server, isi nilai, mode 600. |
| `Caddyfile.fond.example` | Contoh blok Caddy (sumber kebenaran tetap file server). |

## Setup server (ringkas)

1. **Struktur**: `/srv/qouver/apps/fond/{monorepo,scripts,logs,env,web}`.
2. **Deploy key**: key khusus untuk clone repo privat `fond` (jangan pakai key project lain).
3. **Env**: `cp env/fond-api.env.example /srv/qouver/apps/fond/env/fond-api.env`,
   isi `DB_*` + `FOND_GIT_URL`, `chmod 600`.
4. **DB**: buat role + database `fond` di `qouver-postgres` (`CREATE ROLE fond LOGIN ...`).
5. **Unit**: salin `fond-api.container` ke `~/.config/containers/systemd/`,
   `systemctl --user daemon-reload`.
6. **Script**: salin `deploy-vps.sh` ke `/srv/qouver/apps/fond/scripts/`, `chmod +x`.
7. **Webhook**: tambah hook `fond` ke `/srv/qouver/config/webhook.json` (secret baru
   dibuat di server, **tidak** masuk repo). Pastikan env `FOND_GIT_URL` tersedia
   untuk webhook service.
8. **Caddy**: tambah blok dari `Caddyfile.fond.example`, `caddy validate`, reload.
9. **Secrets GitHub** (untuk job deploy API): `VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY`.

## Health

- API: `GET http://127.0.0.1:8099/q/health/live` (dan `/q/health`).
- Ping: `GET /api/ping`.
- Web: `https://fond.qouver.com/`.
