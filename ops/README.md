# Deploy — fond

Kontrak deploy fond. Sudah berjalan di produksi (`https://fond.qouver.com`);
langkah di bawah adalah ringkasan setup dan referensi operasional.

## Ringkasan jalur

Satu jalur, mengikuti pola cbs/sds/majadu (build **di VPS**, tanpa registry):

```
push main → GitHub webhook → ops/scripts/deploy-vps.sh (di VPS)
   ├─ git fetch + reset
   ├─ podman build API (image) → localhost/fond-api:local → restart fond-api →
   │  /q/health/live
   ├─ pnpm run build web → swap folder statis ($APP_DIR/web, yang dilayani Caddy)
   └─ podman pull ghcr.io/nferdazel/fond-web:sha-<7> → localhost/fond-web:local →
      restart fond-web → /healthz 8094 harus melaporkan rev commit itu
```

- **Registry hanya untuk image web** (`ghcr.io/nferdazel/fond-web`). API tetap
  dibangun di VPS.
- **Tanpa secrets di VPS**: CI push pakai `GITHUB_TOKEN`, paketnya publik.
- CI (`.github/workflows/ci.yml`) test + audit + build image, bukan deploy.

## Perilaku script

- **Ref wajib, fail-closed.** `deploy-vps.sh <repo> <ref>`. Hanya
  `refs/heads/main` yang dideploy; ref kosong/event lain → `skip` (`exit 0`).
  Manual: `ops/scripts/deploy-vps.sh fond refs/heads/main`.
- **Health gate.** Setelah restart, script menunggu `/q/health/live` (fond-api).
  Gagal sehat → `log ERROR` + `exit 1` — jangan "sukses" palsu. Untuk web,
  gate-nya `/healthz` di `127.0.0.1:8094` dan harus menyebut rev commit yang
  barusan ditarik (`{"rev":"<sha>","part":"web"}`).
- **Pull web fail-closed.** Hanya `manifest unknown` yang dianggap "commit ini
  belum punya image" (job `image-web` belum selesai) — web lama dibiarkan.
  Registry/auth mati = `exit 1`, bukan sukses palsu. Tag yang disimpan hanya
  `:local` dan `:prev` untuk API maupun web.
- **Self-update script & unit.** Script menyalin versi terbaru dirinya
  (`scripts/deploy-vps.sh`), helper (`smoke.sh`, `rollback.sh`), dan unit quadlet
  (`fond-api.container`, `fond-web.container`) dari repo, lalu
  `systemctl --user daemon-reload`. Penggantian script server WAJIB lewat `mv`
  (inode baru), bukan `cp` ke file yang sedang dieksekusi (`cp` pernah menghentikan
  deploy, 2026-10-12).
- **Build image API**: `podman build` di `apps/api` (multi-stage: Nim → Debian
  slim; detail di `apps/api/Dockerfile`). Web: `pnpm install --frozen-lockfile` + `pnpm run build`.
- **Publish hanya loopback**: `127.0.0.1:8099`.

## Berkas

| Berkas | Fungsi |
|---|---|
| `deploy-vps.sh` | Deploy API (build image) + web (folder statis + image nginx). Dipanggil webhook. Ref-guard `main`. |
| `hook.fond.json.example` | Manifest webhook (placeholder secret; nilai asli hanya di server). |
| `fond-api.container` | Unit quadlet API. Salin ke `~/.config/containers/systemd/`. |
| `fond-web.container` | Unit quadlet web nginx (`127.0.0.1:8094`). Ikut disync oleh script. |
| `env/fond-api.env.example` | Contoh env. Salin ke server, isi nilai, mode 600. |
| `Caddyfile.fond.example` | Contoh blok Caddy (sumber kebenaran tetap file server). |

## Setup server (ringkas)

1. **Struktur**: `/srv/qouver/apps/fond/{monorepo,scripts,logs,env,web}`.
2. **Deploy key**: key khusus untuk clone repo privat `fond` (jangan pakai key project lain).
3. **Env**: `cp env/fond-api.env.example /srv/qouver/apps/fond/env/fond-api.env`,
   isi `DB_*` + `FOND_GIT_URL`, `chmod 600`.
4. **DB**: buat **database baru** `fond` + role `fond_app` di `qouver-postgres`
   (superuser: `qouver`). Mengikuti pola `cbs_app`/`sds_app`/`majadu_app`:
   ```sql
   CREATE ROLE fond_app LOGIN PASSWORD '<password-kuat>';
   CREATE DATABASE fond OWNER fond_app;
   ```
   (Bukan schema baru di DB lain — mengikuti pola `bm`/`cbs`/`sds`/`skyward`.)
   Tabel dibuat otomatis oleh runner migrasi app saat start (menulis ke tabel
   `flyway_schema_history` — nama tabel warisan Flyway, sengaja dipertahankan
   agar riwayat migrasi lama tetap terbaca).
   Lalu isi `DB_USER=fond_app` di `fond-api.env`.
5. **Unit**: salin `fond-api.container` ke `~/.config/containers/systemd/`,
   `systemctl --user daemon-reload`.
6. **Script**: salin `deploy-vps.sh` ke `/srv/qouver/apps/fond/scripts/`, `chmod +x`.
7. **Webhook**: tambah hook `fond` ke `/srv/qouver/config/webhook.json` (secret baru
   dibuat di server, **tidak** masuk repo). Pastikan env `FOND_GIT_URL` tersedia
   untuk webhook service.
8. **Caddy**: tambah blok dari `Caddyfile.fond.example`, `caddy validate`, reload.

## Pemasangan pertama: urutan token ingest

Token ops dicetak **sekali** ke stdout dan hanya disimpan sebagai hash SHA-256,
jadi salin langsung ke tempat rahasianya saat itu juga.

- **Sebelum boot pertama** (DB masih kosong): `fond ops-token issue <app>` membuat
  baris `ops_app` sekaligus mengembalikan token.
- **Setelah boot pertama**: app membuat baris `ops_app` sendiri saat start
  (`ensureAppByName`), jadi `issue` menjawab `app '<app>' sudah ada: pakai rotate`
  dan yang benar adalah `fond ops-token rotate <app>`.

Dengan kontainer yang sudah jalan: `podman exec <container> /app/fond ops-token issue <app>`
(atau `rotate`). Rotasi memperbarui baris yang sama karena `ops_app.name` UNIQUE;
`revoke` menghapus barisnya.

## Health

- API: `GET http://127.0.0.1:8099/q/health/live` (dan `/q/health`).
- Ping: `GET /api/ping`.
- Web: `https://fond.qouver.com/`.

## Verifikasi pasca-build pertama

- Jalankan image dengan env produksi dan pastikan API hidup + migrasi jalan:
  `podman run --rm --env-file env/fond-api.env localhost/fond-api:local`, lalu cek
  log `migrasi: N diterapkan` (runner menulis ke `flyway_schema_history`) dan
  `fond-api (nim) listening`.
- Health: `/q/health/live` harus 200. Kalau proses mati diam-diam, cek log — app
  Nim mencatat exception tak tertangkap, tidak keluar tanpa jejak.
