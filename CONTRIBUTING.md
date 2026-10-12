# Kontribusi — fond

Repo satu orang, tapi standarnya tetap.

## Alur

Repo ini dikerjakan solo: commit langsung ke `main`, lalu push saat diminta.
CI (`.github/workflows/ci.yml`) berjalan pada setiap push dan **hanya menjalankan
test** — bukan build/deploy. Deploy dipicu webhook setelah push.

1. Commit kecil & fokus (micro-commit). Pesan jelas.
2. Verifikasi hijau (lihat bawah) sebelum push.
3. Push ke `main`.

Bila kelak ada kontributor lain: buat branch, PR ke `main`, CI harus hijau.

## Aturan kode

- **API (Java)**: `./gradlew test` hijau (butuh PostgreSQL). Format:
  `./gradlew spotlessCheck` (perbaiki: `spotlessApply`). Ikuti gaya Quarkus.
  jOOQ untuk SQL.
- **Web (Svelte/TS)**: `npm ci`, lalu `npm run check`, `npm test`,
  `npm run build`, dan `npm run format:check` hijau. TypeScript strict.
- **Jangan commit** secret, `.env` asli, atau artefak build.
- **Skema DB**: perubahan lewat file Flyway baru (`V<n>__...sql`), bukan edit migrasi lama.

## Commit

Pesan dalam bahasa Indonesia atau Inggris, konsisten. Contoh:
`feat(billing): tambah generator nomor invoice`
`fix(api): perbaiki mapping jOOQ invoice`
