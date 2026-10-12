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
3. **Nilai uang** menyimpan `currency` + `exchange_rate`. Transaksi kas
   (pembayaran) menyimpan juga `amount_idr` (kurs di-freeze saat transaksi, basis
   laporan). Invoice tidak menyimpan `amount_idr` — nilainya diturunkan dari item
   × kurs saat dibutuhkan. Lihat `V1__init.sql`.
4. **JVM Quarkus + AppCDS + JVM tuning** (bukan native). Native GraalVM terlalu
   berat untuk di-build di VPS 2 vCPU. Build tetap **di VPS** (pola sama dengan
   project lain) — tidak ada registry.
5. **Kontrak deploy seragam** dengan project Qouver lain (ref-guard, HMAC, health gate).

## Modul (paket Java)

Modular monolith dalam satu service, batas lewat paket:

```
com.qouver.fond.auth        User, hashing, sesi, filter
com.qouver.fond.freelance   Klien, project
com.qouver.fond.billing     Invoice, pembayaran, PDF
com.qouver.fond.money       Utilitas uang (MoneyMath)
com.qouver.fond.dashboard   Ringkasan (summary)
com.qouver.fond.monitor     Scheduler cek uptime, insiden, notifikasi
com.qouver.fond.server      Dashboard server (read-only) + SSE
com.qouver.fond.common      ApiException, error mapper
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
   └─► GitHub webhook ──► deploy/deploy-vps.sh (di VPS)
          ├─ git fetch + reset
          ├─ podman build API (JVM) -> localhost/fond-api:local -> restart
          └─ npm run build web -> swap folder statis
```

- **Tanpa registry / GHCR.** Tanpa secrets GitHub.
- CI (`.github/workflows/ci.yml`) hanya menjalankan test & pemeriksaan statis
  (`./gradlew spotlessCheck` lalu `./gradlew test`; web: `npm ci`, `npm run check`,
  `npm run format:check`, `npm test`, `npm run build`; gitleaks) — bukan build/deploy.

## Optimasi runtime

| Optimasi | Efek |
|---|---|
| **AppCDS** (`quarkus.package.jar.appcds.enabled`) | archive kelas → startup lebih cepat |
| `-XX:MaxRAMPercentage=50` | batasi heap |
| `-XX:+UseSerialGC` | GC ringan, hemat CPU |
| `-XX:TieredStopAtLevel=1` | startup lebih cepat |
| `-Xshare:auto` | pakai CDS bila ada; aman bila tidak |

Native image (GraalVM) ditunda — perlu build di mesin dengan RAM besar (bukan VPS ini).
