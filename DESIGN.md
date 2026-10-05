# DESIGN.md — fond

> Arah desain untuk `fond`, panel kerja internal.
> **Siapa penulis:** arah ini ditulis oleh agen (bukan pemilik produk) dengan brief
> faktual tentang produk. Peringatan jujur: arah buatan agen cenderung ke selera
> default AI. Karena itu arah ini **dipatok pada fakta produk** (alat kerja solo,
> padat data, dipakai harian), bukan pada tren landing page. Bila pemilik ingin
> arah yang lebih personal, ia yang menggantinya.

Dial: **ENERGY 1 / RHYTHM 2 / MOTION 1**

Design Read: *Panel kerja internal untuk satu pemilik produk (freelance + operasi
server), gaya utilitarian-tenang bergaya Linear/GitHub, dial ENERGY 1 / RHYTHM 2 /
MOTION 1.*

---

## 1. Identitas

- **Produk:** `fond` — panel internal: klien, project, catatan waktu, invoice, blog, server.
- **Audiens:** satu pengguna (pemilik), dipakai harian, sering dari HP.
- **Sifat:** alat kerja, bukan showcase. Prioritas: **kepadatan informasi yang jelas**,
  kecepatan, konsistensi. Bukan hiburan visual.
- **Karakter:** tenang, rapi, percaya diri, utilitarian. Sedikit "hangat" agar tidak
  dingin (bukan korporat steril).
- **Bukan:** landing page. Tidak ada hero, pricing, testimonial, atau CTA marketing.

## 2. Palet (maksimal 2 core + 1 aksen)

Neutral sebagai fondasi; satu aksen sebagai penanda.

| Peran | Light | Dark | Alasan |
|---|---|---|---|
| Latar kanvas | `#f7f7f6` | `#16181c` | Abu hangat (bukan putih steril), lembut untuk mata kerja lama |
| Permukaan | `#ffffff` | `#1e2126` | Pemisah dari kanvas dengan makna elevasi |
| Teks utama | `#1b1d21` | `#e8e9ea` | Kontras tinggi (≥ 4.5:1) |
| Teks sekunder | `#5b6068` | `#a3a8b0` | Metadata/label, tetap ≥ 4.5:1 |
| Garis | `#e3e4e2` | `#2c3036` | Batas halus, bukan dekorasi |
| **Aksen** | `#2f6f4f` (hijau hutan) | `#5fae85` | Penanda aksi utama. Hijau = "kerja/tenang", bukan biru-ungu default AI |
| Bahaya | `#b3261e` | `#f2837c` | Hapus/peringatan saja |

Alasan aksen hijau, bukan biru: biru adalah default model (dan biru-ungu gradien
dilarang R-01). Hijau hutan memberi `fond` karakter yang tenang dan spesifik, dan
lolos kontras di kedua tema.

**Aturan:** aksen hanya di aksi utama, fokus, dan satu penanda aktif. Tidak untuk
semua tombol/ikon/garis (R-29). Tidak ada gradien (R-01).

## 3. Tipografi

- **Satu keluarga sans** untuk semuanya, alasan: panel padat data, butuh keseragaman
  dan angka yang rapi. Bukan font "khas AI".
- **Pilihan:** `system-ui` stack (San Francisco / Segoe UI / Roboto / Noto). Alasan:
  (1) nol biaya webfont, penting untuk VPS kecil dan aplikasi internal; (2) terasa
  native di tiap OS; (3) tidak terikat tren font yang berumur pendek. Boleh diganti
  ke webfont kalau kelak ada identitas brand.
- **Mono** hanya untuk angka teknis (port, id, log) dengan rasio proporsional,
  bukan heading besar bergaya terminal (R-06).
- **Skala tipe (fluid, `clamp`):** body 0.9–1rem, label 0.8rem, judul halaman
  1.25–1.5rem. Tidak ada heading raksasa; ini alat kerja, bukan poster.
- **Uppercase** hanya untuk label tabel kecil dengan tracking normal (bukan
  "HOW IT WORKS" berjauhan).

## 4. Bentuk & elevasi

- **Radius:** satu set kecil, dipakai bertingkat (R-11). Input/tombol `6px`,
  kartu/panel `10px`. Bukan pill di segala hal.
- **Elevasi:** permukaan datar sebagai default. Bayangan hanya untuk elemen yang
  benar-benar terangkat (dialog, menu). Alasan elevasi ditulis saat dipakai (R-12).
- **Garis** `1px` sebagai pemisah struktural (tabel, header), bukan dekorasi.
- **Glow/glass:** tidak dipakai. Alasan: tidak melayani hierarki apa pun di panel
  padat; menambah noise (R-10, R-13).

## 5. Tata letak (utamakan reflow, bukan mengecil)

- **Mobile-first**, tiga state bukan dua (R-03, layoutmobile):
  - **< 720px:** satu kolom. Form jadi **sheet/panel bawah** atau di atas daftar,
    daftar penuh lebar. Nav utama jadi **bottom bar**.
  - **720–1080px:** dua kolom (daftar + form) bila muat.
  - **> 1080px:** konten maksimum `72rem`, tetap dua kolom dengan gutter lega.
- **Navigasi:** di mobile, **bottom nav** (ikon + label) untuk tujuan utama; bukan
  hamburger kosong (R-24; nav punya tujuan nyata). Semua entri nav menuju halaman
  yang benar-benar ada.
- **Padding skala mobile** (lebih kecil dari desktop), bukan desktop di HP.
- **Target sentuh ≥ 44×44px** dengan jarak (R-03).
- **Tabel padat** di mobile: prioritaskan kolom keputusan; sisanya bisa jadi
  baris kedua atau disembunyikan dengan makna. Tidak boleh overflow horizontal.

## 6. Komponen inti

- **DataTable:** `head` + `body` snippet; empty state jujur ("Belum ada klien." +
  aksi), bukan "No data".
- **FormField:** label + kontrol + pesan error inline.
- **Button:** primer (aksen), sekunder (garis), bahaya (merah). Aksen hanya di primer.
- **Banner error:** latar merah lembut, ikon teks, aksi bila relevan.
- **Dialog:** overlay + panel, tutup dengan Escape, fokus terjebak (R-32).
- **State wajib tiap layar data:** loading (teks "Memuat…", bukan skeleton palsu),
  empty (jelaskan + aksi), error (sebab + langkah) (R-27).

## 7. Gerak (motion)

- MOTION 1: hanya transisi hover/focus dan transisi buka-tutup (≤150ms). Tidak ada
  loop tanpa henti, tidak ada parallax. Alasan: panel kerja, gerak tak melayani apa
  pun selain transisi state (R-19).

## 8. Bahasa & penulisan

- Bahasa Indonesia, ringkas, tanpa buzzword ("seamless", "AI powered") (R-16).
- Label aksi spesifik: "Simpan", "Hapus", "Tambah klien" (bukan "Submit"/"Get Started") (R-15).
- Tanpa em dash (—) (R-02). Tanpa emoji di UI (antislop-ui).
- Angka/format: `id-ID` (1.000.000), tanggal `dd MMM yyyy`.

## 9. Identitas (motif)

Motif `fond`: **kepadatan yang tenang**. Ciri berulang:
- Header halaman ringkas (judul + satu aksi), tidak ada subtitle dekoratif.
- Data ditampilkan dengan label kecil di atas, nilai besar di bawah (bukan kartu
  berwarna-warni).
- Garis struktural tipis, bukan bayangan.
- Wordmark teks `fond` huruf kecil (tanpa logo karangan, R-23).

## 10. Yang dihindari (khusus fond)

- Gradien biru-ungu, glow, glass, grid latar (R-01, R-07, R-10, R-13).
- Em dash dan emoji (R-02).
- Halaman yang hanya mengecil di HP, atau tabel overflow horizontal (R-03).
- Ikon sparkle/star/lightning sebagai hiasan fitur (R-04).
- Angka statistik karangan di dashboard (R-17).
- Kloning produk populer; `fond` harus tetap terasa milik sendiri (R-30).
