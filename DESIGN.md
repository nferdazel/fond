# DESIGN.md — fond (v3: Editorial-Industrial Instrument)

> Arah desain untuk `fond`, panel kerja internal.
> **Arah:** ditulis agen berbasis fakta produk (alat kerja solo, padat data, dipakai
> harian, mobile). Bukan berasal dari selera halaman tren.
> **Pemilik arah:** pemilik produk boleh mengganti kapan pun.

Dial: **ENERGY 3 / RHYTHM 3 / MOTION 3**

Design Read: *Panel kerja internal untuk satu pemilik (freelance + operasi server),
gaya **editorial-industrial instrument** (tipografi-led, grid disiplin, satu aksen
berkarakter, data hidup sebagai hero), dial ENERGY 3 / RHYTHM 3 / MOTION 3.*

> **Revisi v2 (2026-10-05):** arah naik kelas dari utilitarian-tenang ke
> editorial-industrial. Alasan: pemilik ingin "keren, unik, timeless, tidak AI-ish".
> Yang timeless = tipografi, grid, aksen tunggal, gerak bermakna. Yang tidak timeless
> (isometric 3D, gradient mesh, glass, glow neon) ditolak sebagai identitas.
>
> **Revisi v3 (2026-10-12):** peta alur hidup di halaman Server nyatanya dirender
> sebagai **satu scene WebGL** (`ServerScene.svelte`, kamera perspektif, bukan
> isometrik), bukan `FlowMap` SVG seperti §8 versi v2. Keputusan pemilik: scene itu
> dipertahankan. Alasan satu baris: paket yang bergerak itu data nyata (bukan
> dekorasi), dan scene seperti ini hanya ada satu di seluruh aplikasi. Dial tidak
> berubah (ENERGY 3 / RHYTHM 3 / MOTION 3). Batasnya ada di §1.6 dan §5: larangan 3D
> sebagai **identitas** tetap berlaku.

---

## 1. Prinsip (mengikat)

1. **Tipografi memimpin.** Karakter `fond` datang dari huruf dan skala, bukan warna
   atau efek. Kalau logo ditukar dan rasanya masih sama, arah ini gagal (R-20).
2. **Satu aksen, disiplin.** Terakota dipakai tegas tapi hemat: arah alur, angka
   kunci, penanda aktif. Bukan di semua tombol/ikon/garis.
3. **Data hidup adalah hero.** Peta alur & monitoring server adalah momen "keren",
   karena **data yang bergerak** memang bermakna, bukan dekorasi.
4. **Ruang sebagai struktur.** Whitespace memisahkan dan menyusun irama, bukan sisa.
5. **Efek melayani data.** Setiap efek (garis bergerak, grain, glow) harus menjawab
   "apa yang disampaikan?". Tanpa jawaban, efek itu slop.
6. **Timeless > tren.** Tidak ada isometric 3D, gradient mesh, glassmorphism, glow
   neon, bento grid sebagai identitas. Satu pengecualian (v3): scene WebGL peta alur
   di halaman Server. Bukan isometrik, bukan identitas, hanya satu (lihat §5).

## 2. Identitas: "instrumen presisi"

`fond` terasa seperti **panel kontrol instrumen**: presisi, tenang, informatif, tapi
punya karakter. Rujukan rasa: panel mesin Swiss, jurnal editorial, instrumen audio
profesional. Bukan SaaS marketing, bukan dashboard Dribbble.

**Motif (berulang):**
- Garis aksen tipis yang menandai arah (alur, header aktif, pemisah penting).
- Angka kunci besar, label kecil di atasnya (kontras tipografi).
- Sudut tegas, radius kecil, tanpa bayangan lembut.
- Peta alur bergaris dengan paket bergerak: "aliran" jadi tanda visual `fond`.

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
| **Aksen** | `#b23a1a` | `#e4683f` | **Terakota.** Arah, angka kunci, aktif |
| Bahaya | `#a5271f` | `#f0827a` | Hapus/peringatan saja |

Aturan: aksen di arah alur, angka kunci, header/tab aktif. Tidak di semua tombol
(R-29). Tidak ada gradien sebagai identitas (R-01).

## 4. Tipografi (karakter utama)

- **Display/UI:** **Archivo** (grotesk industrial) + **Archivo Expanded** untuk
  judul bila tersedia. Alasan: grotesk industrial cocok "instrumen", dan menyatu
  dengan brand Qouver tanpa harus identik. Fallback: system-ui.
- **Mono:** untuk angka teknis (id, port, log, metrik) agar presisi terbaca.
- **Skala dramatis (kontras):** label `0.72rem` uppercase tracking kecil; body
  `0.95rem`; judul halaman `clamp(1.6rem, 1.2rem + 2vw, 2.4rem)`; **angka hero**
  besar (`2.4rem`) dengan `font-variant-numeric: tabular`.
- **Aturan:** judul besar, label kecil; tidak ada heading sedang "aman".
- Tidak pakai monospace untuk heading (R-06). Uppercase hanya label pendek.

## 5. Bentuk, garis, efek visual

- **Radius:** tegas. Kontrol `4px`, panel `8px`. Bukan pill (R-11).
- **Garis:** `1px` sebagai struktur (grid, tabel, tab). Garis **aksen 2px** menandai
  arah/aktif.
- **Elevasi:** hampir tanpa bayangan. Dialog pakai bayangan tegas (bukan lembut).
- **Efek visual yang DIIZINKAN (melayani data):**
  - **Garis alur bergerak** pada peta alur (menandai arah & aktivitas).
  - **Glow aksen** hanya pada elemen yang menandai state hidup nyata (titik server
    hidup, node alur). Maksimal 1-2 elemen per layar (R-13).
  - **Grain halus** pada kanvas (tekstur kertas) bila tidak mengganggu keterbacaan.
    Alasan: tekstur memberi rasa material, membedakan dari "kartu AI yang bersih".
  - **Scene WebGL peta alur** (v3, pengecualian tunggal): satu scene, kamera
    perspektif (bukan isometrik), memuat data nyata (node layanan + paket bergerak).
    Batas mengikat: hanya di halaman Server; `canvas` `aria-hidden="true"` dan data
    yang sama tetap tersedia sebagai teks di DOM; hormati `prefers-reduced-motion`
    (animasi berhenti, data tetap terbaca); warna node memakai token tema yang sama
    dengan UI. Alasan: alur adalah data hidup, dan satu scene bukan identitas.
- **Dilarang:** gradient mesh, glassmorphism, glow di banyak elemen, isometric 3D,
  kartu seragam berwarna-warni.

## 6. Tata letak (reflow, RHYTHM 3)

- **Mobile-first, tiga state:** `<720px` satu kolom, form jadi **sheet bawah**;
  `720-1080px` dua kolom; `>1080px` maksimum `78rem`.
- **RHYTHM 3:** komposisi berbeda antar halaman/section, bukan seragam:
  - Ringkasan: pita metrik lebar + **peta alur besar sebagai hero**.
  - Invoice: tab + tabel padat + panel.
  - Server: **monitoring bergaya instrumen** (gauge/bar hidup) + log.
- **Nav:** mobile = **bottom nav** (bukan hamburger kosong); desktop = baris atas
  dengan garis aksen pada item aktif. Nav mencerminkan halaman yang ada (R-24).
- **Target sentuh >= 44px**, jarak antar kontrol (R-03).

## 7. Gerak (MOTION 3) & real-time

Animasi **bermakna**, dengan alasan:

- **Peta alur hidup** (Ringkasan & Server): paket/garis bergerak dari Klien →
  Project → Waktu → Ditagih → Lunas. Kepadatan = data nyata.
- **Server real-time via SSE**: metrik host (load/memori/disk) dan status layanan
  didorong server → klien. Visual:
  - **Denyut nadi load** (garis bergerak mengikuti load nyata).
  - **Meter memori/disk** terisi real-time.
  - **Node layanan** berdenyut saat hidup, redup saat mati.
- **Counter & meter** tumbuh saat data masuk.
- **Aturan:** semua hormati `prefers-reduced-motion` (dinonaktifkan, data tetap
  terbaca). Tidak ada loop yang tak menandai state nyata. Tidak ada parallax.

## 8. Komponen

- **PageHeader**: judul besar + label kecil + slot aksi.
- **StatPita**: pita metrik — angka hero (aksen) + label kecil; hierarki jelas.
- **DataTable**: header uppercase kecil, garis struktur; zebra halus; scoped untuk a11y.
- **FormField**: label kecil + kontrol + hint.
- **Sheet** (mobile) / **Panel** (desktop): form.
- **Modal**: focus trap, Escape, `role=dialog`.
- **Toast**: umpan balik aksi (simpan/hapus), `aria-live`.
- **FlowMap**: peta alur hidup. Implementasi saat ini `ServerScene` (satu scene
  WebGL, lihat §5); SVG tetap boleh dipakai untuk peta alur baru yang lebih ringkas.
- **LiveServer**: meter & metrik real-time (SSE).
- **State wajib:** loading, empty (sebut aksi berikut), error (sebab + langkah).

## 9. Bahasa & i18n

- **Bahasa utama: English** (default). Tersedia Indonesia.
- Katalog `en`/`id`; fungsi `t(key, params)`; pilihan disimpan; deteksi locale.
- **Semua string UI lewat katalog** (tidak ada teks keras).
- Nada: ringkas, presisi, tanpa buzzword (R-16). Tanpa em dash (R-02), tanpa emoji.
- Angka/tanggal: ikut locale aktif (format `id-ID` atau `en-US`).

## 10. A11y (mengikat)

- Kontras >= AA di kedua tema; fokus terlihat; `prefers-reduced-motion` dihormati.
- Fokus **terkunci** di dialog; `aria-live` untuk aksi & status live.
- Tabel: `<caption>`/`scope`; landmark (`nav`,`main`); skip-link.
- Tab: `role=tablist/tab/tabpanel` + navigasi panah.

## 11. Yang dihindari

- Isometric 3D, gradient mesh, glassmorphism, glow neon, bento grid (tidak timeless).
  Pengecualian tunggal scene WebGL peta alur: lihat §5.
- Em dash, emoji, buzzword.
- Efek tanpa makna; animasi loop yang mengganggu.
- Kartu seragam berwarna-warni; ikon sparkle/lightning.
- Kloning produk populer (Linear/Vercel/Stripe) sebagai identitas (R-30).
