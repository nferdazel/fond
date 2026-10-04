# Arsitektur — fond

## Bentuk

Container tunggal (`fond-api`) melayani JSON API. Web adalah **file statis**
(dibangun `adapter-static`), diserve Caddy. Tidak ada container web.

```
Browser ── HTTPS ──► fond.qouver.com (Caddy)
                        ├── /            → /srv/qouver/apps/fond/web (statis)
                        └── /api/*       → reverse_proxy 127.0.0.1:8099 (fond-api)
                                                    │
                                            qouver-postgres (DB fond)
```

## Prinsip

1. **Satu container API + file web statis.** Tidak ada server Node.
2. **Skema DB dimiliki bersama** oleh `qouver-postgres`; diperintah Flyway.
3. **Semua nilai uang** menyimpan `amount`, `currency`, `exchange_rate`, `amount_idr`
   (kurs di-freeze saat transaksi). Lihat `V1__init.sql`.
4. **Native image** agar RAM kecil (VPS terbatas). Build di CI.
5. **Kontrak deploy seragam** dengan project Qouver lain (ref-guard, HMAC, health gate).

## Modul (paket Java)

Modular monolith dalam satu service, batas lewat paket:

```
com.qouver.fond.freelance   Klien, project, time entry
com.qouver.fond.billing     Invoice, payment, expense, PDF
com.qouver.fond.cms         Post, integrasi git
com.qouver.fond.server      Dashboard (read-only)
```

## Integrasi blog ke qouver.com

`fond` menulis markdown + commit ke repo `qouver_web`; push memicu CI situs.
Situs tetap statis. Detail: `PLAN_FOND.md` §6 (opsi C).

## Perbedaan dari project lain

| | project lain | fond |
|---|---|---|
| Build API | di VPS (webhook) | di CI (Java native terlalu berat untuk VPS) |
| Runtime | Go | Java native |
| Web | campur (statis/Next.js) | statis (Svelte) |

## Jalur deploy (dua lintasan)

Karena API dibangun di CI sementara webhook GitHub terpicu saat push (sebelum
image siap), deploy dipisah:

```
push main
   ├─► GitHub webhook ──► deploy-vps.sh ──► build+deploy WEB (di VPS)
   │
   └─► Actions "Build & Deploy API"
         ├─ build native image (Dockerfile)
         ├─ push ke ghcr.io
         └─ job deploy-api: SSH ke VPS ──► podman pull + tag + restart fond-api
```

- **Web**: `deploy/deploy-vps.sh` (build di VPS, swap atomik `web.new` → `web`).
- **API**: `.github/workflows/build-deploy.yml` job `deploy-api` (SSH, setelah push image).
