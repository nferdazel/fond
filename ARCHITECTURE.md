# Arsitektur — fond

## Bentuk

Container tunggal (`fond-api`) melayani JSON API. Web adalah **file statis**
(dibangun `adapter-static`), hari ini masih diserve Caddy langsung dari folder.

```
Browser ── HTTPS ──► fond.qouver.com (Caddy)
                        ├── /            → reverse_proxy 127.0.0.1:8094 (fond-web, AKTIF)
                        │                  folder /srv/qouver/apps/fond/web = target rollback
                        └── /api/*       → reverse_proxy 127.0.0.1:8099 (fond-api)
                                                    │
                                            qouver-postgres (DB fond)
```

Web dilayani container `fond-web` + nginx: image `ghcr.io/nferdazel/fond-web:sha-<7>`
ditarik di VPS, `/healthz` diverifikasi, tag `:local`/`:prev` dirotasi. Blok
Caddy di host sudah `reverse_proxy 127.0.0.1:8094` (diverifikasi 2026-11-26);
pohon statis tetap ditulis tiap deploy sebagai jalur rollback.

## Prinsip

1. **Satu container API + file web statis.** Tidak ada server Node.
2. **Skema DB dimiliki bersama** oleh `qouver-postgres`; diperintah berkas migrasi
   di `apps/api/db/migration/` (runner sendiri saat start, riwayat dicatat di
   `flyway_schema_history` — nama tabel warisan yang sengaja dipertahankan).
3. **Nilai uang** menyimpan `currency` + `exchange_rate`. Transaksi kas
   (pembayaran) menyimpan juga `amount_idr` (kurs di-freeze saat transaksi, basis
   laporan). Invoice tidak menyimpan `amount_idr` — nilainya diturunkan dari item
   × kurs saat dibutuhkan. Lihat `V1__init.sql`.
4. **Satu biner Nim** (+ libpq/libssl), dibangun di CI menjadi image podman
   multi-stage (`apps/api/Dockerfile`) dan ditarik host sebagai
   `ghcr.io/nferdazel/fond-api:sha-<7>`; image ~93 MB. Tidak ada JVM, tidak ada
   Node, dan tidak ada build di VPS.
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

Satu jalur, mengikuti pola cbs/sds/majadu: **image dibangun di GitHub, host hanya
menarik dan memverifikasinya**.

```
push main
   └─► GitHub webhook ──► ops/scripts/deploy-vps.sh (di VPS)
          ├─ ref guard (bukan main = skip) + flock
          ├─ git fetch + reset --hard origin/main
          ├─ pre-deploy dump DB (fail-closed) bila commit menyentuh apps/api/
          ├─ podman pull ghcr.io/nferdazel/fond-api:sha-<7>
          │  -> digest image index, label revision, cosign verify
          │  -> localhost/fond-api:local (:prev ikut) -> restart fond-api
          │  -> /q/health/ready
          └─ podman pull ghcr.io/nferdazel/fond-web:sha-<7>
             -> verifikasi yang sama -> pohon statis ke folder Caddy
             -> localhost/fond-web:local -> restart fond-web -> /healthz 8094
                harus melaporkan rev commit itu
```

- **Registry untuk kedua image** (`ghcr.io/nferdazel/fond-api`, `.../fond-web`).
  Host tidak pernah menjalankan `nim c` atau `pnpm build`; tag yang disimpan di
  host hanya `:local` dan `:prev`.
- **Penandatanganan keyless.** Job `image-api` dan `image-web` memakai
  `id-token: write` dan `cosign sign --yes` atas digest yang barusan di-push. Tag
  `sha-<7>` hanyalah nama berkas sampai `deploy-vps.sh` mencocokkan digest,
  label `org.opencontainers.image.revision`, dan hasil `cosign verify`.
- **Publikasi main-only.** `push:` di job image hanya benar untuk push ke
  `refs/heads/main`; `:main` ikut berpindah hanya di ref itu.
- **Rollback** ke image sebelumnya: `ops/scripts/rollback.sh` menandai ulang
  `localhost/fond-api:prev` menjadi `:local`, restart `fond-api`, lalu
  `smoke.sh`.
- CI (`.github/workflows/ci.yml`) test + audit + build & sign image, bukan deploy.
  `gate` adalah satu-satunya nama job yang dibaca jalur deploy.

## Optimasi runtime

| Hal | Nilai |
|---|---|
| Model proses | satu biner Nim, satu proses, satu port (`8099`) |
| Image | multi-stage: Debian slim + tarball Nim 2.4.0 → `debian:bookworm-slim` (~93 MB) |
| Runtime butuh | `libpq5`, `libssl3`, CA store (TLS memverifikasi sertifikat) |
| Startup | puluhan milidetik; migrasi dijalankan sebelum listen |
| Hardening | user 1001, `NoNewPrivileges`, `DropCapability=ALL`, volume `/:/host:ro` |
