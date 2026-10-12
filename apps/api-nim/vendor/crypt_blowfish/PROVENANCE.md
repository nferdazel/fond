# Provenance — crypt_blowfish (vendored)

Berkas di folder ini **disalin, bukan ditulis ulang**. Tujuannya (lihat
`NIM_PLAN.local.md` D-11): build image Docker harus deterministik dan tidak boleh
bergantung pada repo pihak ketiga yang bisa hilang atau bergerak.

| Item | Nilai |
|---|---|
| Isi | `crypt_blowfish.c`, `crypt_blowfish.h` |
| Asal langsung | paket `bcryptrocks` 0.1.1 (Codeberg), revisi git `d7c2bd9d39ca438285cf2720c779ef9400948ed1` |
| Asal sebenarnya | klon [Openwall `crypt_blowfish`](https://github.com/openwall/crypt_blowfish) (diambil 8 Januari 2026 oleh pembuat paket) |
| Penulis | Solar Designer `<solar at openwall.com>`, 1998–2014 |
| Lisensi | **public domain** — "No copyright is claimed, and the software is hereby placed in the public domain." (pernyataan lengkap ada di kepala `crypt_blowfish.c`; teks asli dipertahankan utuh) |
| sha256 `crypt_blowfish.c` | `d850f7aadcebfe6dc211652a459feb90aa3739409972d3a7dfa8c9349b648ec6` |
| Wrapper asli paket | disimpan sebagai `bcryptrocks-wrapper-reference.nim.txt` (hanya rujukan; **tidak** dikompilasi) |

**Soal akhir baris (dicek 2026-10-12).** Berkas dari paket aslinya ber-CRLF
(sha256 `7aae6777a350584b7572e973013ad0f5f4d7a87a062ddfdef91ac583d97bed24`),
sedangkan repo ini ber-kebijakan `* text=auto eol=lf` — jadi yang **tersimpan di
git adalah bentuk LF**, dan itulah sha256 pada tabel di atas. Dibuktikan:
`git show HEAD:apps/api-nim/vendor/crypt_blowfish/crypt_blowfish.c | shasum -a 256`
menghasilkan nilai yang sama dengan berkas di disk. Isi kode identik; yang
berbeda hanya akhir baris.

Fungsi C yang dipakai (lihat `crypt_blowfish.h`):

- `_crypt_gensalt_blowfish_rn` — membuat salt dari byte acak.
- `_crypt_blowfish_rn` — menghitung hash dari (key, setting).

Pembungkus Nim kita ada di `src/auth/bcrypt.nim`, bukan di sini, supaya berkas
vendor tetap bisa dibandingkan apa adanya dengan upstream.
