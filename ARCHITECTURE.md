# Arsitektur — fond

## Bentuk

Container tunggal (`fond-api`) melayani JSON API. Web adalah **file statis**
(dibangun `adapter-static`), hari ini masih diserve Caddy langsung dari folder.

```
Browser ── HTTPS ──► fond.qouver.com (Caddy)
                        ├── /            → /srv/qouver/apps/fond/web (statis, AKTIF)
                        │                  atau reverse_proxy 127.0.0.1:8094 (fond-web, siap)
                        └── /api/*       → reverse_proxy 127.0.0.1:8099 (fond-api)
                                                    │
                                            qouver-postgres (DB fond)
```

Jalur kedua (container `fond-web` + nginx) sudah dibangun dan di-deploy tiap
commit yang menyentuh `apps/web`: image `ghcr.io/nferdazel/fond-web:sha-<7>`
ditarik di VPS, `/healthz` diverifikasi, tag `:local`/`:prev` dirotasi. Blok
Caddy di host belum dipindah ke 8094, jadi prod masih memakai folder statis.

## Prinsip

1. **Satu container API + file web statis.** Tidak ada server Node.
2. **Skema DB dimiliki bersama** oleh `qouver-postgres`; diperintah berkas migrasi
   di `apps/api/db/migration/` (runner sendiri saat start, riwayat dicatat di
   `flyway_schema_history` — nama tabel warisan yang sengaja dipertahankan).
3. **Nilai uang** menyimpan `currency` + `exchange_rate`. Transaksi kas
   (pembayaran) menyimpan juga `amount_idr` (kurs di-freeze saat transaksi, basis
   laporan). Invoice tidak menyimpan `amount_idr` — nilainya diturunkan dari item
   × kurs saat dibutuhkan. Lihat `V1__init.sql`.
4. **Satu biner Nim** (+ libpq/libssl), dibangun di VPS sebagai image podman
   multi-stage; build ~90 detik dan image ~93 MB. Tidak ada JVM, tidak ada Node,
   tidak ada registry.
5. **Kontrak deploy seragam** dengan project Qouver lain (ref-guard, HMAC, health gate).

## Modul (folder `apps/api/src/`)

Satu service, batas lewat folder:

```
routes/       Transport: satu berkas per modul (auth, clients, projects, ...)
http.nim      Server HTTP + router (dipakai semua rute)
auth/         User, hashing, sesi, filter
freelance/    Klien, project
billing/      Invoice, pembayaran, PDF (penulis PDF sendiri, tanpa dependency)
money.nim     Utilitas uang (tanpa float)
summary/      Ringkasan (dashboard)
monitor/      Scheduler cek uptime, insiden, notifikasi, watchdog
server/       Dashboard server (read-only) + SSE
db.nim        Pool koneksi + query (SQL bertanda tanya)
migrate.nim   Runner migrasi (riwayat: flyway_schema_history)
```

> Catatan: paket `cms` **belum ada** — CMS masih rencana. Time entry dan expense
> sudah dihapus (V4, V8); invoice kini menautkan ke project (V10), harga project
> = `price` + `hours` dengan tarif per jam dihitung turunan (V9).

## Integrasi blog ke qouver.com

`fond` akan menulis markdown + commit ke repo `qouver_web`; push memicu CI situs.
Situs tetap statis. **Belum diimplementasikan.**

## Deploy

Satu jalur, mengikuti pola cbs/sds/majadu:

```
push main
   └─► GitHub webhook ──► ops/scripts/deploy-vps.sh (di VPS)
          ├─ git fetch + reset
          ├─ podman build API (image Nim) -> localhost/fond-api:local -> restart -> health
          ├─ pnpm run build web -> swap folder statis (yang dilayani Caddy sekarang)
          └─ podman pull ghcr.io/nferdazel/fond-web:sha-<7> -> localhost/fond-web:local
             -> restart fond-web -> /healthz harus melaporkan rev commit itu
```

- **Registry hanya untuk image web.** API tetap dibangun di VPS. Tanpa secrets GitHub:
  CI memakai `GITHUB_TOKEN` untuk GHCR, VPS menarik paket publik.
- CI (`.github/workflows/ci.yml`) menjalankan build + test tanpa DB dengan Nim 2.4.0
  (`setup-nim-action`), lalu pemeriksaan web (`pnpm install --frozen-lockfile`,
  `pnpm run check`, `pnpm run format:check`, `pnpm test`, `pnpm run build`) dan gitleaks — bukan
  build/deploy.

## Optimasi runtime

| Hal | Nilai |
|---|---|
| Model proses | satu biner Nim, satu proses, satu port (`8099`) |
| Image | multi-stage: Debian slim + tarball Nim 2.4.0 → `debian:bookworm-slim` (~93 MB) |
| Runtime butuh | `libpq5`, `libssl3`, CA store (TLS memverifikasi sertifikat) |
| Startup | puluhan milidetik; migrasi dijalankan sebelum listen |
| Hardening | user 1001, `NoNewPrivileges`, `DropCapability=ALL`, volume `/:/host:ro` |
