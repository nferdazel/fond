# fond-api (Nim)

Port backend `fond` dari Quarkus/Java (`../api`) ke Nim. **Bukan** versi produksi:
versi yang live tetap yang Java. Lihat `NIM_PLAN.local.md` (rencana) dan
`NIM_BACKLOG.local.md` (daftar item) di root repo — keduanya gitignored.

Aturan utama: **kontrak REST tidak boleh berubah.** Frontend SvelteKit tidak
disentuh, jadi bentuk JSON/status/cookie harus sama dengan versi Java.

## Prasyarat

- Nim 2.2.x (`brew install nim`) — sekaligus membawa `nimble`.

## Build & jalan

```sh
nimble build -d:release     # atau: nim c -o:fond src/fond.nim
PORT=8099 ./fond
curl -s localhost:8099/api/ping   # {"service":"fond-api","status":"ok"}
```

Port default 8099 (sama dengan versi Java), bisa di-override lewat `PORT`.

## Layout

```
src/
├── fond.nim        titik masuk: baca konfigurasi, daftarkan rute, jalankan server
├── http.nim        router tipis + helper JSON/error (tanpa dependensi luar)
└── routes/         satu berkas per modul (ping, auth, freelance, billing, ...)
```

Lapisan tetap mengikuti `AGENTS.md` §1 — Resource → Service → Repository —
hanya teknologinya yang berganti.
