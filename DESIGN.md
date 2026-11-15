# DESIGN.md — fond (v4: Ledger Presisi)

> Arah desain untuk `fond`, panel kerja internal.
> **Arah:** ditulis agen berbasis fakta produk (alat kerja solo, padat data, dipakai
> harian, mobile). Bukan berasal dari selera halaman tren.
> **Pemilik arah:** pemilik produk boleh mengganti kapan pun.

Dial: **ENERGY 3 / RHYTHM 3 / MOTION 3**

Design Read: *Halaman buku besar bergaris untuk satu operator. Tipografi-led, satu
angka raksasa per layar, terakota hanya tiga arti, data hidup sebagai teks mono yang
presisi.* Dial ENERGY 3 / RHYTHM 3 / MOTION 3.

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

---

## 1. Prinsip (mengikat)

1. **Tipografi memimpin.** Karakter `fond` datang dari huruf dan skala, bukan warna
   atau efek. Kalau logo ditukar dan rasanya masih sama, arah ini gagal (R-20).
2. **Satu aksen, tiga arti.** Terakota hanya boleh berarti: (a) angka yang memegang
   layar, (b) posisi lo / aktif, (c) ada yang perlu lo urus (telat, fault). Tidak di
   tombol, tidak di setiap konfirmasi, tidak di hiasan.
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
   neon, bento grid. Satu pengecualian: scene canvas peta alur di halaman Server.

## 2. Identitas: "buku besar bergaris"

`fond` terasa seperti **halaman buku besar satu operator**: kertas hangat, garis tinta,
angka tabular, tenang tapi punya karakter. Rujukan rasa: buku kas, jurnal editorial,
instrumen audio profesional. Bukan SaaS marketing, bukan dashboard Dribbble, bukan
admin template berfont bagus.

**Motif (berulang):**
- Garis tinta sebagai struktur: rule 2px saat section mulai, hairline antar baris.
- Satu angka tabular raksasa per layar, label kecil di atasnya.
- Angka, id, port, timestamp, state: selalu mono tabular. Tidak ada data dalam Archivo.
- Terakota hanya tiga arti (§1.2), dan itu yang membuatnya terbaca sebagai "lihat sini".

Uji identitas: ganti logo dan nama produk, harus tetap terasa `fond`. Kalau jawabannya
"font bagus", arah ini gagal.

## 3. Palet (2 core + 1 aksen)

Aksen **terakota** dari identitas Qouver (`#b23a1a`). Terverifikasi kontras.

| Peran | Light | Dark | Alasan |
|---|---|---|---|
| Kanvas | `#f4f1ea` | `#141311` | Kertas hangat (keluarga paper Qouver), nyaman lama |
| Permukaan | `#fffdf8` | `#1c1a17` | Panel naik dari kanvas |
| Permukaan-2 | `#ece8df` | `#242119` | Baris/zebra, kontrol |
| Teks | `#141311` | `#f4f1ea` | Tinta (sama `--ink` Qouver) |
| Teks muted | `#5f5c55` | `#a8a29a` | Label; >= 4.5:1 |
| Garis | `#d8d2c4` | `#2e2b26` | Struktur, bukan dekorasi |
| **Aksen** | `#b23a1a` | `#e4683f` | **Terakota.** Tiga arti di §1.2 |
| Bahaya | `#a5271f` | `#f0827a` | Fault/hapus saja |
| OK | `#1f7a4d` | `#e2f0e8` | Hanya state semantik (lunas, hidup) |

Aturan: aksen tiga arti, tidak di semua tombol (R-29). `button.primary` bukan terakota
lagi: isi `--text`, teks `--canvas`, satu saklar fisik di atas instrumen, bukan CTA SaaS.
`--ok` adalah state semantik, bukan aksen dekoratif. Tidak ada gradien (R-01).

## 4. Tipografi (karakter utama)

- **Satu keluarga: Archivo, file variabel yang sudah ada** (`archivo-var.woff2`,
  34 KB, self-hosted). Terukur 2026-11-15: hanya satu axis, `wght` 100–600. Tidak ada
  axis `wdth`, jadi "expanded" tidak bisa diambil dari file ini; tidak ada webfont
  kedua, tidak ada Archivo Expanded.
- **Berat:** deklarasi di atas 600 tidak menebalkan apa pun karena
  `font-synthesis-weight: none` (`app.css`). Slice baru memakai berat yang benar-benar
  ada (maksimal 600). Deklarasi 700/800 lama dibersihkan hanya di berkas yang slice-nya
  memang menyentuh.
- **Mono:** untuk semua angka teknis (id, port, log, metrik, uang, timestamp).
- **Skala dramatis (kontras), token di `app.css`:** label `--fs-micro` `0.68rem`;
  `--fs-small` `0.82rem`; body `--fs-body` `0.95rem`; `--fs-h2` `1.15rem`; judul
  halaman `--fs-title` `clamp(1.6rem, 1.2rem + 2vw, 2.4rem)`; **figure**
  `--fs-figure` `clamp(3rem, 2rem + 7vw, 7.5rem)` untuk satu angka per layar, dengan
  `font-variant-numeric: tabular`.
- **Aturan:** judul besar, label kecil, tidak ada heading sedang "aman". Uppercase
  hanya label pendek. Tidak pakai mono untuk heading (R-06).

## 5. Bentuk, garis, efek visual

- **Radius:** `0` pada section bergaris, `4px` pada kontrol, `6px` pada objek
  mengambang (modal, drawer, toast).
- **Garis:** `2px solid var(--text)` saat section mulai; `1px solid var(--line)` antar
  baris. Garis aksen 2px hanya untuk arti kedua dan ketiga (§1.2).
- **Kotak:** hanya objek yang benar-benar mengambang di atas halaman dan kontrol.
  `.panel`, `.stat-grid`, `.meter-card`, `.client-card` berhenti jadi kotak berbingkai.
- **Elevasi:** hampir tanpa bayangan. Dialog pakai bayangan tegas (bukan lembut).
- **Efek visual yang DIIZINKAN (melayani data):**
  - **Grain halus** pada kanvas, 5px, kerapatan sekarang, kedua tema. Jangan dinaikkan,
    itu biaya paint saat scroll.
  - **Scene canvas peta alur** (satu-satunya): hanya di halaman Server, `aria-hidden`,
    data yang sama tetap ada sebagai teks di DOM, warna node memakai token tema,
    gerak mengikuti §7.
- **Dilarang:** gradient mesh, glassmorphism, glow di banyak elemen, isometric 3D,
  kartu seragam berwarna-warni, badge yang menjelaskan produknya sendiri.

## 6. Tata letak (reflow, RHYTHM 3)

- **Shell:** desktop = sidebar sticky `15rem`; mobile = drawer, bukan hamburger kosong.
  Nav memuat lima halaman yang benar-benar ada: `/`, `/work`, `/invoice`, `/server`,
  `/cms`. Item aktif = rail terakota 2px di kiri, tanpa fill latar (fill plus rail itu
  dua sinyal untuk satu fakta).
- **Measure:** `.content` maksimum `78rem` (token `--measure`), `margin-inline: auto`.
  Di atas 1440px halaman tidak boleh melebar sampai tepi.
- **Mobile-first, tiga state:** `<720px` satu kolom, form jadi **sheet bawah**;
  `720-1080px` dua kolom; `>1080px` maksimum `78rem`.
- **Irama vertikal:** satu skala `--space-1..7`, tiga jarak section yang sah:
  `--space-7` sebelum section yang mulai subjek baru, `--space-5` antara header dan
  isinya, `--space-3` di dalam blok bergaris. Tidak ada jarak "rasa-rasanya".
- **RHYTHM 3:** komposisi berbeda antar halaman, bukan seragam:
  - `/` Ringkasan: satu figure memegang fold plus rail pipeline tipis. Tanpa peta alur.
  - `/work`: indeks klien bergaris sebagai switcher, lalu tabel project.
  - `/invoice`: total ledger menutup tabel, di atas rule tinta selebar tabel.
  - `/server`: satu baris mesin dibaca seperti kalimat, lalu gauge dan scene.
  - `/login`: bukan kartu. Wordmark jadi objek terbesar, satu pintu.
  - `/cms`: lembar kosong yang jujur, kolom asli dengan nilai `—`.
- **Target sentuh >= 44px** pada coarse pointer (R-03), termasuk baris indeks dan nav.

## 7. Gerak (MOTION 3) & real-time

Satu animasi per layar. `240ms` (`--motion-slow`), composite only (`transform`,
`opacity`), tanpa loop. `--motion` `140ms` hanya untuk umpan balik mikro: hover, focus,
press. Entrance tidak pernah 140ms; umpan balik mikro tidak pernah 240ms.

| Layar | Satu gerak | Pemicu | Reduced motion |
|---|---|---|---|
| `/` | rail menggambar sekali; figure menghitung hanya saat nilai berubah setelah mutasi | mount / mutasi | rail penuh, angka langsung |
| `/work` | rule aksen baris aktif memudar masuk (`opacity`) | user memilih klien | langsung tampil |
| `/invoice` | rule total menggambar sekali (`scaleX`) | mount | penuh |
| `/server` | scene satu sapuan per sample/event nyata | sample SSE | frame statis |
| `/login` | rule di bawah wordmark menggambar sekali (`scaleX`) | mount | penuh |
| `/cms` | tidak ada | — | — |

- **Loop yang diizinkan hanya satu:** progress bar loading request, dan itu wajib
  `scaleX`, bukan `width`.
- **Dilarang:** `beaconPulse` (`STREAM: LIVE SSE`), `ledBlink`, `ping` di `Sparkline`.
  Tidak ada loop yang menandai "kodenya jalan".
- **ServerScene:** event-driven. Satu sapuan per sample SSE atau per event nyata, lalu
  berhenti. `requestAnimationFrame` hanya dijadwalkan selama sapuan dan tidak menyambung
  sendiri saat sapuan selesai; frame diam adalah frame penuh. Tanpa stream, tanpa
  interaksi: tidak ada gerak sama sekali.
- **Umpan balik state:** saat stream putus, baris mesin menulis `STALE <umur>` dalam
  `--danger` dan seluruh baris turun ke `--text-muted`. Hilangnya angka hidup itu
  sinyalnya, bukan denyut.
- Semua hormati `prefers-reduced-motion`: render state akhir, tanpa transisi. Tidak ada
  parallax.

## 8. Komponen

- **PageHeader**: judul besar + label kecil + slot aksi. Dasar 2px tinta, tanpa tick
  aksen 3rem (tick itu menambah arti keempat).
- **Figure**: satu angka per layar, `--fs-figure`, mono tabular, label kecil di atas.
- **LedgerIndex**: baris bergaris (nama di `--fs-h2`, meta mono `--fs-micro`, hairline
  antar baris), baris aktif ditandai rule aksen di bawah nama.
- **DataTable**: header uppercase kecil, rule tinta di atas header, garis struktur;
  scoped untuk a11y.
- **FormField**: label kecil + kontrol + hint.
- **Sheet** (mobile) / **Panel** (desktop): form. Panel bukan kotak berbingkai.
- **Modal**: focus trap, Escape, `role=dialog`, satu-satunya tempat bayangan tegas.
- **Toast**: umpan balik aksi (simpan/hapus), `aria-live`.
- **ServerScene**: satu-satunya visual alur di aplikasi (lihat §5 dan §7).
- **LiveServer**: baris mesin, meter, dan metrik real-time (SSE).
- **State wajib per view async:** loading, empty (sebut aksi berikut), error (sebab +
  langkah), dependency down. `—` plus baris retry adalah satu-satunya visual error.
  Jangan pernah menjanjikan nilai cache kalau tidak ada cache.

## 9. Bahasa & i18n

- **Bahasa utama: English** (default). Tersedia Indonesia.
- Katalog `en`/`id`; fungsi `t(key, params)`; pilihan disimpan; deteksi locale.
- **Semua string UI lewat katalog** (tidak ada teks keras). String baru untuk indeks
  klien dan baris mesin masuk ke kedua locale di slice yang sama; tidak ada key yang
  dihapus.
- Nada: ringkas, presisi, tanpa buzzword (R-16). Tanpa em dash (R-02), tanpa emoji.
- Angka/tanggal: ikut locale aktif (format `id-ID` atau `en-US`).

## 10. A11y (mengikat)

- Kontras >= AA di kedua tema; fokus terlihat (`2px solid var(--focus)`, offset 2px);
  `prefers-reduced-motion` dihormati.
- Fokus **terkunci** di dialog; `aria-live` untuk aksi & status live.
- Tabel: `<caption>`/`scope`; landmark (`nav`, `main`); skip-link.
- Tab: `role=tablist/tab/tabpanel` + navigasi panah. Baris indeks yang bisa diklik tetap
  punya state hover, focus-visible, active, dan target 44px.

## 11. Yang dihindari

- Isometric 3D, gradient mesh, glassmorphism, glow neon, bento grid (tidak timeless).
  Pengecualian tunggal scene peta alur: lihat §5.
- Em dash di teks UI, emoji, buzzword.
- Efek tanpa makna; animasi loop yang mengganggu; angka besar di dalam kartu.
- Tumpukan kartu berbingkai seragam selebar sama. Itu tell "admin template" paling
  keras di produk ini.
- Badge yang menjelaskan produknya sendiri (`INSTRUMENT`), tombol primary terakota,
  ikon sparkle/lightning.
- Kloning produk populer (Linear/Vercel/Stripe) sebagai identitas (R-30).
