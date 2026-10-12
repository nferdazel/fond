# Provenance — `vendor/asynchttpserver.nim`

Berkas ini adalah **salinan stdlib Nim 2.2.12** dengan satu perubahan kecil.
Alasan menyalin (bukan menambal di tempat): perilaku `std/asynchttpserver`
menyimpang dari fond-api versi Java, dan temuan itu datang dari harness golden
(N06) — POST tanpa `Content-Length` dijawab **411**, sedangkan Java menjawab
**200** (mis. `POST /api/auth/logout`, `POST /api/monitor-heartbeat/<token>`).
Menyesuaikan harness supaya selalu mengirim `Content-Length: 0` akan
menyembunyikan beda perilaku itu, jadi yang diperbaiki adalah servernya.

| | |
|---|---|
| Sumber | `/opt/homebrew/Cellar/nim/2.2.12_1/nim/lib/pure/asynchttpserver.nim` |
| sha256 sumber | `1fe195570023037aacc8ae18952197624ddbcc3119c0bc9fc61c73605e7e88ce` |
| Lisensi | MIT (stdlib Nim) |
| Tanggal salin | 2026-10-12 |

## Perubahan (satu-satunya)

Dihapus (sekitar baris 332):

```nim
  elif request.reqMethod == HttpPost:
    await request.respond(Http411, "Content-Length required.")
    return true
```

Diganti komentar `DIVERGENCE (fond, D-15)`. Akibatnya POST tanpa
`Content-Length` **dan** tanpa `Transfer-Encoding` dianggap berbadan kosong
(HTTP: RFC 7230 §3.3.2), lalu diteruskan ke callback seperti biasa. Cabang 411
untuk chunked encoding yang rusak (baris ~314) **tidak** disentuh.

Cara memverifikasi diff-nya:

```sh
diff -u /opt/homebrew/Cellar/nim/2.2.12_1/nim/lib/pure/asynchttpserver.nim \
        apps/api-nim/vendor/asynchttpserver.nim
```

## Kalau Nim di-upgrade

Salin ulang berkas dari versi Nim baru, terapkan perubahan yang sama, perbarui
sha256 di atas, lalu jalankan `nimble test` — khususnya test router (`t02`) yang
memuat kasus POST tanpa `Content-Length`.
