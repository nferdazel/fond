# Deploy — fond

Kontrak deploy fond. **Repo GitHub belum ada** saat dokumen ini ditulis; langkah
di bawah adalah yang perlu dilakukan saat setup server nanti.

## Ringkasan jalur

Satu jalur, mengikuti pola cbs/sds/majadu (build **di VPS**, tanpa registry):

```
push main → GitHub webhook → deploy/deploy-vps.sh (di VPS)
   ├─ git fetch + reset
   ├─ podman build API (JVM) → localhost/fond-api:local → restart fond-api
   └─ npm run build web → swap folder statis
```

- **Tanpa GHCR / registry.**
- **Tanpa secrets GitHub.**
- CI (`.github/workflows/ci.yml`) hanya test.

## Berkas

| Berkas | Fungsi |
|---|---|
| `deploy-vps.sh` | Deploy API (build JVM) + web (build static). Dipanggil webhook. Ref-guard `main`. |
| `webhook.json` | Manifest webhook (placeholder secret; nilai asli hanya di server). |
| `fond-api.container` | Unit quadlet API. Salin ke `~/.config/containers/systemd/`. |
| `env/fond-api.env.example` | Contoh env. Salin ke server, isi nilai, mode 600. |
| `Caddyfile.fond.example` | Contoh blok Caddy (sumber kebenaran tetap file server). |

## Setup server (ringkas)

1. **Struktur**: `/srv/qouver/apps/fond/{monorepo,scripts,logs,env,web}`.
2. **Deploy key**: key khusus untuk clone repo privat `fond` (jangan pakai key project lain).
3. **Env**: `cp env/fond-api.env.example /srv/qouver/apps/fond/env/fond-api.env`,
   isi `DB_*` + `FOND_GIT_URL`, `chmod 600`.
4. **DB**: buat **database baru** `fond` + role di `qouver-postgres`:
   ```sql
   CREATE ROLE fond LOGIN PASSWORD '...';
   CREATE DATABASE fond OWNER fond;
   ```
   (Bukan schema baru di DB lain — mengikuti pola `bm`/`cbs`/`sds`/`skyward`.)
   Tabel dibuat otomatis oleh Flyway saat aplikasi start.
5. **Unit**: salin `fond-api.container` ke `~/.config/containers/systemd/`,
   `systemctl --user daemon-reload`.
6. **Script**: salin `deploy-vps.sh` ke `/srv/qouver/apps/fond/scripts/`, `chmod +x`.
7. **Webhook**: tambah hook `fond` ke `/srv/qouver/config/webhook.json` (secret baru
   dibuat di server, **tidak** masuk repo). Pastikan env `FOND_GIT_URL` tersedia
   untuk webhook service.
8. **Caddy**: tambah blok dari `Caddyfile.fond.example`, `caddy validate`, reload.

## Health

- API: `GET http://127.0.0.1:8099/q/health/live` (dan `/q/health`).
- Ping: `GET /api/ping`.
- Web: `https://fond.qouver.com/`.

## Verifikasi pasca-build pertama

- Cek nama archive CDS di image: `podman run --rm localhost/fond-api:local ls /deployments/`
  → pastikan ada `app-cds.jsa`; kalau beda, sesuaikan `-XX:SharedArchiveFile` di Dockerfile.
