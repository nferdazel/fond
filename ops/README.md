# Deploy — fond

Kontrak deploy fond. Sudah berjalan di produksi (`https://fond.qouver.com`);
langkah di bawah adalah ringkasan setup dan referensi operasional.

## Ringkasan jalur

Satu jalur, sama dengan cbs/sds/majadu: **image dibangun di GitHub, host hanya menarik
dan memverifikasinya**. Tidak ada build di VPS.

```
push main → GitHub webhook → ops/scripts/deploy-vps.sh (di VPS)
   ├─ ref guard (bukan main = skip), flock
   ├─ git fetch + reset
   ├─ pre-deploy dump DB (fail-closed) bila commit menyentuh apps/api/
   ├─ podman pull ghcr.io/nferdazel/fond-api:sha-<7> → verifikasi digest + cosign
   │  → localhost/fond-api:local → restart fond-api → /q/health/ready
   ├─ podman pull ghcr.io/nferdazel/fond-web:sha-<7> → verifikasi & tag :local
   │  → ekstrak pohon statis ke $APP_DIR/web → restart fond-web → /healthz 8094
   └─ simpan revisi yang benar-benar di-deploy ke .deployed_rev
```

- **Registry untuk kedua image** (`ghcr.io/nferdazel/fond-api`, `.../fond-web`).
  Host tidak pernah menjalankan `nim c` atau `pnpm build`.
- **Tag yang disimpan di host hanya `:local` dan `:prev`**, untuk API dan web.
- CI (`.github/workflows/ci.yml`) test + audit + build & sign image, bukan deploy.

## Perilaku script

- **Ref wajib, fail-closed.** `deploy-vps.sh <repo> <ref>`. Hanya
  `refs/heads/main` yang dideploy; ref kosong/event lain → `skip` (`exit 0`).
  Manual: `ops/scripts/deploy-vps.sh fond refs/heads/main`.
- **Health gate.** Setelah restart, script menunggu `/q/health/ready` (fond-api):
  endpoint itu menjalankan `SELECT 1` dan menjawab 503 bila Postgres tidak terjangkau.
  `/q/health/live` **bukan** gate — isinya string statis, jadi container yang kehilangan
  DB tetap terlihat sehat olehnya (2026-11-21: fond-api crash "gagal koneksi PostgreSQL"
  setelah reboot dan gate lama menyebutnya sehat). Pesan gagal menyebut `live=` dan
  `ready=` sekaligus. Untuk web, gate-nya `/healthz` di `127.0.0.1:8094` dan harus
  menyebut rev commit yang barusan ditarik (`{"rev":"<sha>","part":"web"}`).
- **Pre-deploy dump.** `fond.nim` menjalankan `runMigrations` saat start, jadi setiap
  deploy `apps/api` bisa mengubah skema. Sebelum container disentuh, script menjalankan
  `scripts/backup-pre-deploy.sh` (fail-closed: script hilang atau dump tidak terbaca =
  deploy dibatalkan). Dump harian jam 02:00 tidak menutupi deploy sore, dan rollback
  image `:prev` tidak mengembalikan data. Retensi: 10 dump terbaru.
- **Pull web fail-closed.** Hanya `manifest unknown` yang dianggap "commit ini
  belum punya image" (job `image-web` belum selesai) — web lama dibiarkan.
  Registry/auth mati = `exit 1`, bukan sukses palsu.
- **Self-update script & unit.** Script menyalin versi terbaru dirinya
  (`scripts/deploy-vps.sh`), helper (`smoke.sh`, `rollback.sh`), dan unit quadlet
  (`fond-api.container`, `fond-web.container`) dari repo, lalu
  `systemctl --user daemon-reload`. Penggantian script server WAJIB lewat `mv`
  (inode baru), bukan `cp` ke file yang sedang dieksekusi (`cp` pernah menghentikan
  deploy, 2026-10-12).
- **Build image**: dilakukan CI (`.github/workflows/ci.yml`, job `image-api`/`image-web`),
  lalu di-scan trivy, diberi SBOM, di-push, dan ditandatangani cosign sebagai
  `ghcr.io/nferdazel/fond-{api,web}:sha-<7>`. VPS hanya menarik dan memverifikasi
  (`deploy-vps.sh`). Build lokal untuk debug: `podman build` di `apps/api` atau
  `apps/web` (bukan jalur rilis).
- **Publish hanya loopback**: `127.0.0.1:8099`.

## Berkas

| Berkas | Fungsi |
|---|---|
| `deploy-vps.sh` | Deploy API (pull image) + web (pohon statis + image nginx). Dipanggil webhook. Ref-guard `main`. |
| `backup-pre-deploy.sh` | Dump `fond` sebelum deploy yang membawa migrasi; fail-closed, retensi 10. |
| `smoke.sh` | Cek satu endpoint pasca-deploy (default `/q/health/ready`). |
| `rollback.sh` | Kembalikan API ke `:prev` lalu jalankan `smoke.sh`. |
| `hook.fond.json.example` | Manifest webhook (placeholder secret; nilai asli hanya di server). |
| `fond-api.container` | Unit quadlet API. Salin ke `~/.config/containers/systemd/`. |
| `fond-web.container` | Unit quadlet web nginx (`127.0.0.1:8094`). Ikut disync oleh script. |
| `env/fond-api.env.example` | Contoh env. Salin ke server, isi nilai, mode 600. |
| `Caddyfile.fond.example` | Contoh blok Caddy (sumber kebenaran tetap file server). |
| `tests/test_deploy_hook.py` | Enam kasus untuk `deploy-vps.sh` (ref guard, health gate, dump, ops events), stubbed, tanpa VPS. Jalan di `task.d/gate-full.local.sh` dan CI. |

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
   Blok ini membuat `fond_app` **pemilik** database; lihat bagian "Hak akses database" untuk target dan SQL pemisahan role migrasi (belum dijalankan).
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

## Hak akses database

Keadaan di bawah ini **diukur** di `qouver-postgres` pada 2026-11-25 23:19 WIB
(PostgreSQL 19.0), bukan disalin dari rencana. Perintah pengukurnya ada di akhir
bagian ini.

| Aspek | Keadaan sekarang (2026-11-25) |
|---|---|
| Role aplikasi | `fond_app` — LOGIN, tanpa SUPERUSER / CREATEDB / CREATEROLE / BYPASSRLS |
| Role lain berawalan `fond` | tidak ada; hanya `fond_app` |
| Pemilik database `fond` | `fond_app` |
| Pemilik schema `public` | `pg_database_owner`, yaitu pemilik DB — jadi efektif `fond_app` |
| `nspacl` schema `public` | `{pg_database_owner=UC/pg_database_owner,=U/pg_database_owner}` |
| `CREATE` di schema `public` untuk `fond_app` | ya (`has_schema_privilege` = true) |
| Tabel | 17 tabel, semuanya milik `fond_app`, termasuk `flyway_schema_history` |
| View di `public` | 2 view `pg_stat_statements*` milik `qouver`, tidak terkait app |
| Hak `fond_app` per tabel | SELECT, INSERT, UPDATE, DELETE, **TRUNCATE**, **REFERENCES**, **TRIGGER** di 17 dari 17 tabel |
| Sequence | 15, semuanya milik `fond_app`, tanpa GRANT eksplisit (dipakai sebagai pemilik) |
| DEFAULT PRIVILEGES | tidak ada (`pg_default_acl` kosong) |
| Keanggotaan role | tidak ada |

Artinya role runtime saat ini adalah **pemilik** database, schema dan seluruh objek,
sehingga ia memegang DDL penuh: `TRUNCATE`, `REFERENCES`, `TRIGGER`, dan `CREATE`
di schema. Batas "least privilege" belum ada sama sekali; yang membatasi hanya
fakta bahwa `fond_app` bukan superuser.

### Target

| Aspek | Target |
|---|---|
| Role migrasi | `fond_migrator` — pemilik database, schema, tabel dan sequence; hanya dipakai langkah migrasi |
| Role runtime | `fond_app` — bukan pemilik apa pun; SELECT, INSERT, UPDATE, DELETE pada tabel app, USAGE+SELECT pada sequence |
| DDL | tidak mungkin lewat `fond_app`: tanpa `CREATE` di schema, tanpa TRUNCATE/REFERENCES/TRIGGER |
| Objek baru | otomatis mewarisi hak runtime lewat `ALTER DEFAULT PRIVILEGES FOR ROLE fond_migrator` |
| Riwayat migrasi | `flyway_schema_history` hanya ditulis role migrasi; proses runtime tidak membukanya (runner membaca/menulis tabel itu hanya saat migrasi jalan) |

### SQL yang harus dijalankan, berurutan

> **Belum dijalankan (2026-11-25).** Alasan: push masih dibekukan, dan
> `fond-api` di produksi masih menjalankan migrasi pada koneksi runtime
> (`FOND_MIGRATIONS_DIR=/migrations`, `DB_USER=fond_app` di
> `/srv/qouver/apps/fond/env/fond-api.env`). Mencabut hak sebelum langkah migrasi
> dipisah akan membuat start container berikutnya gagal di runner migrasi.
>
> **Aturan urutan, jangan dibalik:** (1) deploy dulu kode yang memisahkan langkah
> migrasi ke kredensial `fond_migrator` — tanpa unit baru: `fond.nim` membuka
> koneksi migrasi sendiri bila `FOND_MIGRATION_DB_USER` diisi, menjalankan
> migrasi di sana, lalu **menutupnya sebelum server menerima request**. Pool
> runtime tetap memakai `DB_USER`/`DB_PASSWORD` (DML saja). Tambahkan di
> `/srv/qouver/apps/fond/env/fond-api.env` (mode 600):
> `FOND_MIGRATION_DB_USER=fond_migrator` + `FOND_MIGRATION_DB_PASSWORD=<password migrator>`;
> (2) deploy satu kali dan pastikan log start berbunyi
> `migrasi (fond_migrator): N diterapkan` dan app tetap melayani; (3) baru
> jalankan blok DCL ini; (4) buktikan DDL ditolak lewat probe di bawah.
>
> Catatan jujur soal bunyi aturannya: "REVOKE hanya setelah migrasi di bawah
> `fond_app` terbukti gagal" tidak bisa dieksekusi apa adanya di satu database,
> karena `CREATE` oleh `fond_app` tetap berhasil sampai haknya dicabut. Padanan
> yang benar dan bisa dibuktikan: **sebelum** DCL, buktikan migrasi berjalan
> dengan role migrasi (satu baris log di atas, dan `DB_USER` tidak lagi muncul
> sebagai pemilik objek baru); **sesudah** DCL, buktikan DDL dari koneksi runtime
> ditolak. Kalau bukti negatif itu wajib ada sebelum produksi disentuh, jalankan
> blok DCL ini dulu pada klon sekali pakai dari dump.
>
> Jalur mundur: hapus `FOND_MIGRATION_DB_USER`/`_PASSWORD` dari env dan restart.
> App kembali menjalankan migrasi pada koneksi runtime — hanya berarti lagi bila
> blok DCL di bawah **belum** dijalankan; sesudahnya, migrasi memang harus lewat
> role migrasi.

```sql
-- 0. Prasyarat: langkah migrasi sudah terpisah dan sudah terbukti (lihat aturan urutan).

-- 1. Role migrasi terpisah (password kuat, disimpan hanya di env server).
CREATE ROLE fond_migrator LOGIN PASSWORD '<password-kuat>';

-- 2. Pindahkan kepemilikan tingkat database dan schema.
ALTER DATABASE fond OWNER TO fond_migrator;
ALTER SCHEMA public OWNER TO fond_migrator;

-- 3. Pindahkan kepemilikan seluruh objek milik fond_app (tabel + sequence).
--    REASSIGN OWNED mencabut hak yang dimiliki/diberikan role lama; sisanya
--    dirapikan langkah 4. Jalankan hanya saat terhubung ke DB fond.
REASSIGN OWNED BY fond_app TO fond_migrator;

-- 4. Pasang ulang hak runtime secara minimal.
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM fond_app;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM fond_app;
REVOKE ALL ON SCHEMA public FROM fond_app;
GRANT USAGE ON SCHEMA public TO fond_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO fond_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO fond_app;

-- 5. Objek baru dari role migrasi otomatis memberi hak runtime yang sama.
ALTER DEFAULT PRIVILEGES FOR ROLE fond_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO fond_app;
ALTER DEFAULT PRIVILEGES FOR ROLE fond_migrator IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO fond_app;
```

Bedakan dua hal: `REASSIGN OWNED` memindahkan **kepemilikan**, sedangkan
`REVOKE`/`GRANT` di langkah 4 memasang **hak akses efektif**. Setelah langkah 3,
jalankan ulang empat query pengukur di bawah; jangan menganggap ACL-nya sudah
bersih tanpa membacanya.

Verifikasi sesudahnya, semuanya harus menjawab sesuai target:

```sql
-- pemilik database harus fond_migrator
select datname, pg_get_userbyid(datdba) from pg_database where datname='fond';
-- semua harus 'false'
select has_schema_privilege('fond_app','public','CREATE');
select has_table_privilege('fond_app','public.client','TRUNCATE');
select has_table_privilege('fond_app','public.client','TRIGGER');
select has_table_privilege('fond_app','public.client','REFERENCES');
-- harus hanya SELECT,INSERT,UPDATE,DELETE
select distinct privilege_type from information_schema.role_table_grants
 where grantee='fond_app' and table_schema='public' order by 1;
```

Probe yang membuktikan jalur lama sudah mati (dijalankan **setelah** langkah 5,
harus gagal dengan `permission denied`):

```sql
-- sebagai fond_app
create table public.zz_perm_probe (id int);
```

Pengukur keadaan sekarang (read-only):

```sql
select rolname,rolsuper,rolcreatedb,rolcreaterole from pg_roles where rolname like 'fond%';
select datname, pg_get_userbyid(datdba) from pg_database where datname='fond';
select nspname, pg_get_userbyid(nspowner), nspacl from pg_namespace where nspname='public';
select table_name, string_agg(privilege_type, ',') from information_schema.role_table_grants
 where grantee='fond_app' group by table_name order by 1;
```

## Log

Nilai di bawah ini dibaca dari konfigurasi **efektif** `systemd-journald` di
qouver1 (Rocky Linux 9.9, systemd 252) pada 2026-11-25 23:20 WIB.

| Setelan | Nilai | Berkas |
|---|---|---|
| `Storage` | `persistent` | `/etc/systemd/journald.conf.d/90-qouver.conf` |
| `SystemMaxUse` | `500M` | `/etc/systemd/journald.conf.d/90-cap.conf` |
| `SystemMaxFileSize` | `50M` | `90-cap.conf` |
| `MaxRetentionSec` | `30day` | `90-qouver.conf` |
| `RuntimeMaxUse` | tidak diset eksplisit (`RuntimeMaxUSec=infinity`) | konfigurasi efektif |
| Pemakaian sekarang | 495M di `/var/log/journal`, 25 berkas `.journal` | `du -sh`, `journalctl --disk-usage` |
| Rentang tersimpan | 2026-11-20 19:41 WIB s/d 2026-11-25 23:20 WIB (±5 hari) | `journalctl` entri terlama/terbaru |
| Disk `/` | 79G total, 24G terpakai, 52G bebas (32%) | `df -h` |
| `/run` | 1.5G, 516K terpakai | `df -h` |

`/etc/systemd/journald.conf` sendiri hanya berisi `Audit=`. Semua batas ada di
dua drop-in; jangan menambahkan nilai yang sama di berkas utama karena akan
bertabrakan dengan drop-in.

Yang perlu diketahui: cap ukuran **menang lebih dulu** daripada retensi waktu.
Pemakaian 495M dari 500M berarti journal sudah berputar pada batas ukuran, jadi
`MaxRetentionSec=30day` hanya nominal — riwayat nyata yang tersedia ±5 hari.
Penyumbang terbesar 24 jam terakhir: `user@1001.service` (container rootless,
±116 ribu baris), `sshd.service`, `user@0.service`, lalu identifier container
`majadu-api` dan `fond-api`. Kalau nanti perlu riwayat lebih panjang, naikkan
`SystemMaxUse` (disk masih 52G bebas) sebelum menyentuh retensi.

Pengiriman log terpusat (rsyslog/vector ke host lain) **belum diperlukan** pada
skala ini (ISO 27001 A.8.15): satu host, satu journal persisten, log aplikasi
juga ditulis ke log container masing-masing, dan tidak ada kebutuhan korelasi
antar-host. Yang lebih berguna lebih dulu: alarm untuk kejadian yang diawasi
`ops_event`, karena journal lokal memang dirancang hilang. Tinjau ulang bila
muncul host kedua, atau bila ada insiden yang harus ditelusuri melewati jendela
5 hari.

## Health

- API liveness: `GET http://127.0.0.1:8099/q/health/live` — string statis, hanya
  membuktikan prosesnya mendengarkan. Bukan bukti DB terjangkau.
- API readiness: `GET http://127.0.0.1:8099/q/health/ready` — menjalankan `SELECT 1`,
  503 bila Postgres tidak terjangkau. Ini yang dipakai gate deploy dan `smoke.sh`.
- Ping: `GET /api/ping`.
- Web: `https://fond.qouver.com/`.
- Publik: `https://fond.qouver.com/healthz` (di-rewrite ke `/q/health/live`); `/q/*`
  lainnya 404 dari luar by design.

## Verifikasi pasca-build pertama

- Jalankan image dengan env produksi dan pastikan API hidup + migrasi jalan:
  `podman run --rm --env-file env/fond-api.env localhost/fond-api:local`, lalu cek
  log `migrasi: N diterapkan` (runner menulis ke `flyway_schema_history`) dan
  `fond-api (nim) listening`.
- Health: `/q/health/live` 200 dan `/q/health/ready` 200. Kalau proses mati
  diam-diam, cek log — app Nim mencatat exception tak tertangkap, tidak keluar
  tanpa jejak. Kalau ready 503, DB-nya yang belum siap, bukan prosesnya.
