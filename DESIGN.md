# DESIGN.md — fond

> Arah desain untuk `fond`, panel kerja internal.
> **Siapa penulis:** arah ini ditulis oleh agen (bukan pemilik produk) dengan brief
> faktual tentang produk. Peringatan jujur: arah buatan agen cenderung ke selera
> default AI. Karena itu arah ini **dipatok pada fakta produk** (alat kerja solo,
> padat data, dipakai harian), bukan pada tren landing page. Bila pemilik ingin
> arah yang lebih personal, ia yang menggantinya.

Dial: **ENERGY 2 / RHYTHM 2 / MOTION 2**

Design Read: *Panel kerja internal untuk satu pemilik produk (freelance + operasi
server), gaya utilitarian hidup bergaya Linear/GitHub, dial ENERGY 2 / RHYTHM 2 /
MOTION 2.*

> **Revisi 2026-10-05:** MOTION dinaikkan 1 -> 2, ENERGY 1 -> 2. Animasi
> **bermakna** ditambahkan (bukan dekorasi): peta alur kerja hidup di Ringkasan,
> counter/bar yang tumbuh, server dashboard yang berdenyut. Semua tetap menghormati
> `prefers-reduced-motion`. Alasan tertulis di §7.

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

**Aksen diambil dari identitas Qouver** (`qouver_web/web/styles.css`, "Workshop
Broadsheet"): terakota `#b23a1a`. Ini aksen brand yang sudah ada, bukan pilihan
baru, dan kontrasnya terverifikasi.

| Peran | Light | Dark | Alasan |
|---|---|---|---|
| Latar kanvas | `#f3f1ec` | `#16181c` | Kertas hangat (selaras paper `#edeae3` qouver), lembut untuk kerja lama |
| Permukaan | `#ffffff` | `#1e2126` | Pemisah dari kanvas dengan makna elevasi |
| Teks utama | `#141311` | `#eceae4` | Tinta (sama dengan `--ink` qouver), kontras tinggi |
| Teks sekunder | `#5f5c55` | `#a8a49b` | Metadata/label, tetap >= 4.5:1 |
| Garis | `#d9d4c8` | `#2c3036` | Batas halus (keluarga `--rule` qouver) |
| **Aksen** | `#b23a1a` | `#e4683f` | **Terakota Qouver.** Putih di atasnya 5.98:1 (lolos AA) |
| Bahaya | `#b3261e` | `#f2837c` | Hapus/peringatan saja |

**Aturan:** aksen hanya di aksi utama, fokus, dan satu penanda aktif. Tidak untuk
semua tombol/ikon/garis (R-29). Tidak ada gradien (R-01).
Catatan: `--signal #e24e1b` qouver hanya 3.93:1 dengan teks putih, jadi **tidak**
dipakai untuk tombol; terakota `#b23a1a` yang dipakai.

## 3. Tipografi

- **Satu keluarga sans** untuk semuanya, alasan: panel padat data, butuh keseragaman
  dan angka yang rapi.
- **Pilihan:** `system-ui` stack (San Francisco / Segoe UI / Roboto / Noto). Alasan:
  (1) nol biaya webfont, penting untuk VPS kecil dan aplikasi internal; (2) terasa
  native di tiap OS; (3) tidak terikat tren font berumur pendek.
- **Catatan keseragaman brand:** situs publik `qouver_web` memakai **Archivo**
  (sans) + **Fraunces** (serif display). `fond` belum mengadopsinya agar tetap
  tanpa webfont. Bila ingin identitas penuh, `--font-sans` tinggal diarahkan ke
  Archivo (file `archivo-var.woff2` sudah ada di repo `qouver_web`).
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

MOTION 2: transisi state (≤150ms), **plus animasi bermakna** yang menjawab
pertanyaan nyata, bukan hiasan:

- **Peta Alur Kerja (Ringkasan)**: paket kecil mengalir melewati tahap
  `Klien -> Project -> Waktu -> Invoice -> Dibayar`. Jumlah paket per tahap =
  jumlah data nyata. Alasan: `fond` memang punya alur itu; melihat "di mana
  pekerjaan mandek" adalah pertanyaan nyata.
- **Counter & bar (Keuangan)**: angka menghitung naik, batang tumbuh saat dimuat.
  Alasan: memberi sinyal arah/ukuran tanpa membaca tabel.
- **Server (live)**: kartu layanan menandai status, refresh otomatis. Alasan:
  status server memang berubah; yang penting terlihat seketika.

**Aturan:** tidak ada loop tanpa henti yang mengganggu; denyut hanya pada elemen
yang menandai state nyata. **Wajib** menghormati `prefers-reduced-motion: reduce`
(animasi dimatikan, data tetap terbaca). Tidak ada parallax, tidak ada gerak di
latar belakang konten. Setiap animasi punya alasan satu baris di atas (R-19).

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
