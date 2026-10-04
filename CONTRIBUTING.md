# Kontribusi — fond

Repo satu orang, tapi standarnya tetap.

## Alur

1. Buat branch dari `main`.
2. Commit kecil & fokus (micro-commit). Pesan jelas.
3. PR ke `main`. CI harus hijau.
4. Merge.

`main` dijaga: tidak ada push langsung untuk perubahan berarti.

## Aturan kode

- **API (Java)**: `gradle test` hijau. Ikuti gaya Quarkus. jOOQ untuk SQL.
- **Web (Svelte/TS)**: `npm run check` dan `npm run build` hijau. TypeScript strict.
- **Jangan commit** secret, `.env` asli, atau artefak build.
- **Skema DB**: perubahan lewat file Flyway baru (`V<n>__...sql`), bukan edit migrasi lama.

## Commit

Pesan dalam bahasa Indonesia atau Inggris, konsisten. Contoh:
`feat(billing): tambah generator nomor invoice`
`fix(api): perbaiki mapping jOOQ time_entry`
