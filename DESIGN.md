# DESIGN.md — fond (v6: Ink and whitespace)

> Arah desain untuk `fond`, panel kerja internal.
> **Arah:** ditulis agen berbasis fakta produk (alat kerja solo, padat data, dipakai
> harian, mobile). Bukan berasal dari selera halaman tren.
> **Pemilik arah:** pemilik produk boleh mengganti kapan pun.

Dial: **ENERGY 3 / RHYTHM 3 / MOTION 3**

Design Read: *Halaman buku besar bergaris untuk satu operator. Tipografi-led, satu
angka raksasa per layar, satu aksen yang hanya berarti "lihat sini", data hidup
sebagai teks mono yang presisi.* Dial ENERGY 3 / RHYTHM 3 / MOTION 3.

> **Revisi v2 (2026-10-05):** arah naik kelas dari utilitarian-tenang ke
> editorial-industrial. Alasan: pemilik ingin "keren, unik, timeless, tidak AI-ish".
> Yang timeless = tipografi, grid, aksen tunggal, gerak bermakna.
>
> **Revisi v3 (2026-10-12):** peta alur hidup di halaman Server dirender sebagai satu
> scene canvas (`ServerScene.svelte`), bukan `FlowMap` SVG. Keputusan pemilik: scene
> dipertahankan, satu-satunya di aplikasi.
>
> **Revisi v4 (2026-11-15):** dokumen ini disamakan dengan kode setelah audit Fajar
> (`TOTAL_ART_DIRECTION.md`, `OVERVIEW_ART_DIRECTION.md`). v3 sudah tidak cocok dengan
> aplikasi di lima titik: angka hero 2.4rem, peta alur sebagai hero Ringkasan, nav
> desktop baris atas, panel 8px, dan `FlowMap` sebagai komponen. v4 mengganti metafora
> inti dari "instrumen presisi" ke **buku besar bergaris**: garis tinta menggantikan
> kotak, satu angka memegang layar, terakota hanya tiga arti. Yang dihapus: badge
> `INSTRUMENT`, susunan kartu berbingkai seragam, dan tiga animasi loop di `/server`.
>
> **Revisi v5 (2026-11-21, audit Fajar):** pemilik mengganti lapisan token di
> `app.css` pada 2026-11-16 (`4cd7735`, `4884c89`, `b22f9b1`) dan dokumen ini tidak
> ikut. Token yang **benar-benar dikirim** sekarang, dan yang mengikat layar baru:
>
> | Hal | v4 (di body di bawah) | v5 (di `app.css`, berlaku) |
> |---|---|---|
> | Kanvas | kertas hangat `#f4f1ea` | cool grey `#eff1f4` (`#0f1216` dark) |
> | Permukaan | `#fffdf8` | `#ffffff` (`#14171c` dark) |
> | Aksen | terakota `#b23a1a` | biru `#163ca8` (`#7d9bff` dark) |
> | Teks | Archivo variable, self-hosted | system stack (Inter → Segoe → Roboto), tanpa webfont |
> | Skala | `--fs-figure` hingga 7.5rem | `--fs-data` 0.8125rem → `--fs-figure` 4.5rem, rasio 1.25 |
> | Shell | sidebar sticky 15rem | satu bar top 56px, nav di dalamnya |
> | Nav | lima item termasuk `/cms` | empat item: `/`, `/work`, `/invoice`, `/server` |
> | Radius | 0 / 4px / 6px | 2px / 2px / 4px |
> | Motif | grain halus di kanvas | tanpa grain; aturan 1px + rule tinta 2px |
> | Batas kontrol | (tidak ada) | `--control-line`, 3:1 di setiap permukaan (WCAG 1.4.11) |
>
> Body v4 di bawah **tetap dibaca sebagai niat**: "garis bukan kotak", "satu angka
> memegang layar", "satu aksen tiga arti", "gerak menandai state". Yang berubah hanya
> angka dan warna di tabel atas. Kalau nanti pemilik mau kembali ke arah hangat,
> dokumen ini yang direvisi dulu, bukan `app.css` diam-diam.
>
> **Revisi v6 (2026-11-25, build `b5d8988` / PR #44):** pemilik memilih arah
> **Ink and whitespace**. Lapisan token di `apps/web/src/app.css` ditulis ulang dan
> shell, Ringkasan serta Tagihan dibangun ulang di atasnya. Tabel di bawah memuat
> nilai yang **benar-benar dikirim** di commit itu, bukan draf spec:
>
> | Hal | v5 (dikirim sampai sekarang) | v6 (dikirim di rilis ini) |
> |---|---|---|
> | Kanvas | `#eff1f4` (`#0f1216` dark) | `#fbfbfa` (`#0c0c0b` dark) |
> | Permukaan | `#ffffff` (`#14171c` dark) | `#ffffff` (`#141413` dark) |
> | Permukaan-2 | `#f6f7f9` (`#1a1e24` dark) | `#f4f4f2` (`#1a1a18` dark) |
> | Teks | `#12161c` (`#e8ebef` dark) | `#111111` (`#f1f0ed` dark) |
> | Teks muted | `#59616e` (`#98a1ad` dark) | `#6b6b68` (`#8e8e88` dark) |
> | Aksen | biru `#163ca8` (`#7d9bff` dark) | **tidak ada warna aksen**: `--accent: var(--text)`. `--mark` `#a3261b` (`#f08475` dark) merah, hanya untuk "telat" dan destruktif |
> | Garis dekoratif | rule `1px`/`2px` | `--line`, `--line-strong`, `--rule-ink`, `--rule-hair` semuanya `0 none`, jadi layar yang belum dibangun ulang kehilangan garisnya tanpa disentuh |
> | Batas kontrol | `#838b97` (`#5f6a7b` dark) | `#8f8880` (`#756f66` dark), satu-satunya token yang boleh jadi batas kontrol (3:1, WCAG 1.4.11) |
> | Radius | 2px / 2px / 4px | `--radius-sm`, `--radius-md`, `--radius-lg` semuanya `0` |
> | Tipografi | system stack, tanpa webfont | Newsreader 300/400 self-hosted (`static/fonts/`, 2 woff2 + OFL) untuk display, dua fallback metrik Georgia (`size-adjust` 95.8% dan 99.2%) supaya font gagal load tidak menggeser halaman, sans stack untuk data, `--font-mono` untuk string mesin |
> | Tinggi kontrol | lima: 28/30/32/34/38px | tiga: `--control-sm` 28px, `--control-md` 34px, `--control-touch` 44px |
> | `Stat.svelte` | dipakai | dihapus |
>
> **Yang dibuang v6:** kotak kontrol (input jadi garis bawah), warna aksen sebagai
> identitas, semua radius, semua garis dekoratif, dan Google Fonts sebagai jalur
> pengiriman font.
>
> **Yang dibangun di v6 scope 2.** `/work` dan `/server` sekarang komposisi v6 penuh, dan
> lapisan alias v5 sudah dihapus: `--accent`, `--danger`, `--danger-soft`, `--ok-soft`,
> `--focus` dan turunannya tidak ada lagi sebagai nama token, jadi tidak ada jalan kembali ke
> biru aksen tanpa mengubah `DESIGN.md`. `/work`: indeks klien jadi baris tinta dengan rule
> 2px di baris aktif, tanpa garis dan tanpa pita hover; tombol di tabel kehilangan kotaknya.
> `/server`: baris mesin tetap satu kalimat, strip instrumen kehilangan gauge LED-nya dan
> mempertahankan trace di belakang angka, rak monitor kehilangan seluruh kotak dan pill, dan
> `ServerScene` mempertahankan lima node serta tiga bandnya tapi kehilangan bingkai dan
> glow-nya. Satu warna bermakna tetap `--mark`; satu batas kontrol tetap `--control-line`.
>
> Kontrak build-nya bukan dokumen ini: yang mengikat adalah `DESIGN-v6-SPEC.md` di
> folder workloop `2026-11-24-revamp-directions`. `DESIGN.md` arah, spec itu eksekusi.

---

## 1. Prinsip (mengikat)

1. **Tipografi memimpin.** Karakter `fond` datang dari huruf dan skala, bukan warna
   atau efek. Kalau logo ditukar dan rasanya masih sama, arah ini gagal (R-20).
2. **Satu aksen, satu arti.** Aksen hanya boleh berarti "lihat sini": angka yang
   memegang layar, posisi aktif, atau ada yang perlu lo urus. Tidak di setiap tombol,
   tidak di setiap konfirmasi, tidak di hiasan. Konkretnya: satu angka aksen per layar.
3. **Satu angka memegang layar.** `--fs-figure` dipakai sekali per layar. Dua angka
   besar berarti tidak ada yang menang. Data hidup adalah teks mono yang presisi,
   bukan hero.
4. **Garis, bukan kotak.** Container dipisahkan dari halaman oleh rule: `2px` tinta
   saat section mulai, `1px` garis antar baris. Kotak hanya untuk objek yang memang
   mengambang di atas halaman.
5. **Ruang sebagai struktur.** Whitespace memisahkan dan menyusun irama, bukan sisa.
6. **Gerak menandai state.** Setiap animasi harus menjawab "state apa yang ditandai?".
   Tanpa jawaban, efek itu slop.
7. **Timeless > tren.** Tidak ada isometric 3D, gradient mesh, glassmorphism, glow
   neon, bento grid. Satu pengecualian: scene peta alur di halaman Server.

## 2. Identitas: "buku besar bergaris"

`fond` terasa seperti **halaman buku besar satu operator**: kertas netral, garis tinta,
angka tabular, tenang tapi punya karakter. Rujukan rasa: buku kas, jurnal editorial,
instrumen audio profesional. Bukan SaaS marketing, bukan dashboard Dribbble, bukan
admin template berfont bagus.

**Motif (berulang):**
- Garis tinta sebagai struktur: rule 2px saat section mulai, hairline antar baris.
- Satu angka tabular memegang fold, label kecil di atasnya.
- Angka, id, port, timestamp, state: selalu mono tabular. Tidak ada data dalam sans.
- Terakota hanya tiga arti (§1.2), dan itu yang membuatnya terbaca sebagai "lihat sini".

Uji identitas: ganti logo dan nama produk, harus tetap terasa `fond`. Kalau jawabannya
"font bagus", arah ini gagal.

## 3. Palet (2 core + 1 aksen)

Aksen **biru** `#163ca8` (token `--accent`). Nilai di bawah adalah yang dikirim
`app.css` sejak v5; terverifikasi kontras dengan contrast checker.

| Peran | Light | Dark | Alasan |
|---|---|---|---|
| Kanvas | `#eff1f4` | `#0f1216` | Abu dingin netral, tidak berwarna, biar tipografi yang bicara |
| Permukaan | `#ffffff` | `#14171c` | Panel naik dari kanvas |
| Permukaan-2 | `#f6f7f9` | `#1a1e24` | Baris/zebra, kontrol |
| Teks | `#12161c` | `#e8ebef` | Tinta |
| Teks muted | `#59616e` | `#98a1ad` | Label; terukur 5.52:1 / 7.19:1 di kanvas |
| Garis | `#d3d8df` | `#2a3038` | Struktur, bukan dekorasi |
| Garis kuat | `#b9c0ca` | `#3a424d` | Rule antar band; 1.8:1, jadi **bukan** batas kontrol |
| **Batas kontrol** | `#838b97` | `#5f6a7b` | `--control-line`. 3:1 di kanvas, permukaan, permukaan-2 (WCAG 1.4.11) |
| **Aksen** | `#163ca8` | `#7d9bff` | **Biru.** Lihat aturan di bawah |
| Bahaya | `#b02a20` | `#f08a80` | Fault/hapus saja |
| OK | `#0e7a4a` | `#4fc08a` | Hanya state semantik (lunas, hidup) |

Aturan: aksen satu arti, "ini yang perlu dilihat" (§1.2), tidak di semua tombol
(R-29). `button.primary` **memakai** aksen sebagai isi karena tidak ada CTA pemasaran
di panel ini; setiap aksen tambahan di layar harus menang atas yang lain.
`--ok` adalah state semantik, bukan aksen dekoratif. Tidak ada gradien (R-01).

**Batas kontrol ≠ garis hiasan.** Setiap input, select, textarea, tombol, dan node
yang bisa diklik memakai `--control-line` (3:1). `--line` dan `--line-strong` hanya
untuk rule pemisah. Menyatukan keduanya lagi adalah regresi aksesibilitas, dan
`src/lib/tokens.test.ts` menjaganya.

## 4. Tipografi (karakter utama)

- **Satu keluarga: system stack, tanpa webfont.** `--font-sans` = Inter →
  `-apple-system` → Segoe UI → Roboto; `--font-mono` = `ui-monospace` → SF Mono →
  Menlo → Cascadia → Consolas. Tidak ada berkas font di repo dan tidak ada yang
  diambil saat runtime, jadi first paint tidak menunggu `woff2`. Riwayat: v4 memakai
  Archivo self-hosted; berkasnya tidak pernah ada di `static/`.
- **Berat:** `font-synthesis-weight: none` (`app.css`), jadi deklarasi di atas berat
  yang tersedia tidak menebalkan apa pun. Slice baru memakai 500/600; sisa 700/800
  dibersihkan hanya di berkas yang slice-nya memang menyentuh.
- **Mono:** untuk semua angka teknis (id, port, log, metrik, uang, timestamp).
- **Skala enam langkah, rasio 1.25, token di `app.css`:** `--fs-data` `0.8125rem`;
  `--fs-body` `0.9375rem`; `--fs-h3` `1.125rem`; `--fs-h2` `1.5rem`; `--fs-h1`
  `2rem`; **figure** `--fs-figure` `clamp(2.75rem, 1.6rem + 3.6vw, 4.5rem)` untuk
  satu angka per layar, dengan `font-variant-numeric: tabular`. Tidak ada ukuran di
  luar berkas ini.
- **Aturan:** judul besar, label kecil, tidak ada heading sedang "aman". Uppercase
  hanya label pendek. Tidak pakai mono untuk heading (R-06).

## 5. Bentuk, garis, efek visual

- **Radius:** `2px` pada section bergaris dan kontrol (`--radius-sm`/`--radius-md`),
  `4px` pada objek mengambang (modal, drawer, toast).
- **Garis:** `2px solid var(--text)` saat section mulai; `1px solid var(--line)` antar
  baris. Garis aksen 2px hanya untuk arti "lihat sini" (§1.2).
- **Batas kontrol:** `1px solid var(--control-line)`, 3:1 di setiap permukaan. Ini satu-
  satunya garis yang boleh dipakai pada elemen yang bisa diklik.
- **Kotak:** hanya objek yang benar-benar mengambang di atas halaman dan kontrol.
  `.panel` dan `.stat-grid` bukan kotak berbingkai.
- **Elevasi:** hampir tanpa bayangan. Dialog pakai bayangan tegas (bukan lembut).
- **Efek visual yang DIIZINKAN (melayani data):**
  - **Scene peta alur** (satu-satunya): hanya di halaman Server, `aria-hidden`, data
    yang sama tetap ada sebagai teks di DOM, warna node memakai token tema, gerak
    mengikuti §7.
- **Dilarang:** grain/gradient mesh, glassmorphism, glow di banyak elemen, isometric 3D,
  kartu seragam berwarna-warni, badge yang menjelaskan produknya sendiri.

## 6. Tata letak (reflow, RHYTHM 3)

- **Shell:** satu bar atas `56px` (sticky, permukaan), tanpa sidebar dan tanpa drawer.
  Nav memuat empat halaman yang benar-benar ada: `/`, `/work`, `/invoice`, `/server`.
  Tidak ada `/cms`: rutenya tidak ada, jadi tidak masuk nav (R-24). Item aktif =
  underline aksen 2px di bawah label, tanpa fill latar. Di bawah `860px` nav turun ke
  barisnya sendiri dan menggeser mendatar di dalam bar.
- **Measure:** `.content` maksimum `88rem` (token `--measure`), `margin-inline: auto`.
  Di atas 1440px halaman tidak boleh melebar sampai tepi.
- **Mobile-first, tiga state:** `<720px` satu kolom, form jadi **sheet bawah**;
  `720-1080px` dua kolom; `>1080px` maksimum `--measure`.
- **Irama vertikal:** satu skala `--space-1..7`, tiga jarak section yang sah:
  `--space-7` sebelum section yang mulai subjek baru, `--space-5` antara header dan
  isinya, `--space-3` di dalam blok bergaris. Tidak ada jarak "rasa-rasanya".
- **RHYTHM 3:** komposisi berbeda antar halaman, bukan seragam:
  - `/` Ringkasan: satu angka memegang fold plus rail pipeline tipis. Tanpa peta alur.
  - `/work`: indeks klien bergaris sebagai switcher, lalu tabel project.
  - `/invoice`: total ledger menutup tabel, di atas rule tinta selebar tabel.
  - `/server`: satu baris mesin dibaca seperti kalimat, lalu gauge dan scene.
  - `/login`: dua kolom. Pintu di kiri, dinding rail di kanan; di bawah `768px` pintu
    mengisi seluruh layar.
- **Target sentuh >= 44px** pada coarse pointer (R-03), termasuk baris indeks, nav,
  tombol tema, tombol akun, dan menu baris.

## 7. Gerak (MOTION 3) & real-time

Satu animasi per layar. `240ms` (`--motion-slow`), composite only (`transform`,
`opacity`), tanpa loop. `--motion` `140ms` hanya untuk umpan balik mikro: hover, focus,
press. Entrance tidak pernah 140ms; umpan balik mikro tidak pernah 240ms.

| Layar | Satu gerak | Pemicu | Reduced motion |
|---|---|---|---|
| `/` | rail menggambar sekali; node dot fade-in bertahap | mount | rail penuh, dot langsung |
| `/work` | rule aksen baris aktif memudar masuk (`opacity`) | user memilih klien | langsung tampil |
| `/invoice` | rule total menggambar sekali (`scaleX`) | mount | penuh |
| `/server` | tidak ada animasi CSS; scene reflow per sample | sample SSE | sama |
| `/login` | tanpa animasi; rule wordmark statis | — | — |

- **Loop yang diizinkan hanya satu:** progress bar loading request, dan itu wajib
  `scaleX`, bukan `width`. `/work`, `/invoice` dan `/server` memakai rule yang
  menggambar sekali, bukan bar berdenyut.
- **Dilarang:** `beaconPulse` (`STREAM: LIVE SSE`), `ledBlink`, `ping` di `Sparkline`.
  Tidak ada loop yang menandai "kodenya jalan".
- **ServerScene:** dirender sebagai DOM, bukan canvas, dan tanpa `requestAnimationFrame`.
  Tanpa stream, tanpa interaksi: tidak ada gerak sama sekali.
- **Umpan balik state:** saat stream putus, baris mesin menulis `STALE <umur>` dalam
  `--danger` dan seluruh baris turun ke `--text-muted`. Hilangnya angka hidup itu
  sinyalnya, bukan denyut.
- **Live region:** baris mesin **bukan** live region. `STALE <umur>` berdetak tiap
  detik, jadi yang diumumkan adalah satu baris tersembunyi berisi fakta yang berubah
  (jumlah service up, stream putus, reconnecting), sekali per perubahan nyata.
- Semua hormati `prefers-reduced-motion`: render state akhir, tanpa transisi. Tidak ada
  parallax.

## 8. Komponen

- **PageHeader**: judul di `--fs-h2` + sub-line + slot aksi. Dasar 2px tinta.
- **Figure**: satu angka per layar, `--fs-figure`, mono tabular, label kecil di atas.
- **LedgerIndex** (di `/work`): baris bergaris (nama di `--fs-body` 600, meta mono
  `--fs-data`, hairline antar baris), baris aktif ditandai rule aksen di kiri.
- **DataTable**: header mono kecil, rule di atas header, garis struktur; `scope="col"`
  dan `<caption>` opsional.
- **FormField**: label kecil + kontrol + hint.
- **Sheet** (mobile) / **Panel** (desktop): form. Panel bukan kotak berbingkai.
- **Modal**: focus trap, Escape, `role=dialog`, satu-satunya tempat bayangan tegas.
- **Toast**: umpan balik aksi (simpan/hapus), `aria-live`, `role="status"`.
- **ServerScene**: satu-satunya visual alur di aplikasi (lihat §5 dan §7).
- **State wajib per view async:** loading (rule yang menggambar sekali + `aria-busy`),
  empty (sebut aksi berikut), error (sebab + langkah), dependency down. `—` plus baris
  retry adalah satu-satunya visual error. Jangan pernah menjanjikan nilai cache kalau
  tidak ada cache.

## 9. Bahasa & i18n

- **Bahasa UI: English saja.** Katalog `id` dihapus di `21fc157` (2026-11-16); tidak
  ada pilihan locale dan tidak ada deteksi locale. `i18n.intlLocale()` mengembalikan
  `en-US`, jadi angka dan tanggal ikut format itu.
- Semua string UI lewat katalog `en` dan fungsi `t(key, params)` (`lib/i18n.svelte.ts`).
  Tidak ada teks keras di template: kalau butuh string baru, tambahkan key, bukan
  literal. Key tidak dihapus, hanya ditambah.
- Nada: ringkas, presisi, tanpa buzzword (R-16). Tanpa em dash (R-02), tanpa emoji.

## 10. A11y (mengikat)

- Kontras >= AA di kedua tema; fokus terlihat (`2px solid var(--focus)`, offset 2px);
  `prefers-reduced-motion` dihormati.
- **Batas kontrol 3:1** (WCAG 1.4.11): `--control-line` untuk input, select, textarea,
  tombol, dan node yang bisa diklik. `--line`/`--line-strong` hanya untuk rule.
- Fokus **terkunci** di dialog (`createFocusTrap`); `aria-live` untuk aksi, dan **satu**
  live region per layar. Jangan taruh jam berdetak di dalam live region.
- Tabel: `<caption>`/`scope`; landmark (`nav`, `main`); skip-link yang targetnya
  benar-benar menyala saat difokus.
- **Filter bukan tab.** `role=tablist` hanya kalau ada `tabpanel`, roving `tabindex`,
  dan navigasi panah. Kalau cuma menyaring daftar: `role=group` + `aria-pressed`.
- Baris indeks yang bisa diklik tetap punya state hover, focus-visible, active, dan
  target 44px.

## 11. Yang dihindari

- Isometric 3D, gradient mesh, glassmorphism, glow neon, bento grid (tidak timeless).
  Pengecualian tunggal scene peta alur: lihat §5.
- Em dash di teks UI, emoji, buzzword.
- Efek tanpa makna; animasi loop yang mengganggu; angka besar di dalam kartu.
- Tumpukan kartu berbingkai seragam selebar sama. Itu tell "admin template" paling
  keras di produk ini.
- Badge yang menjelaskan produknya sendiri (`INSTRUMENT`), ikon sparkle/lightning.
- Kloning produk populer (Linear/Vercel/Stripe) sebagai identitas (R-30).
- Dokumen ini basi dibanding `app.css`. Kalau token berubah, tabel di atas ikut berubah
  di commit yang sama.
