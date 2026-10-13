-- V9__project_pricing.sql
-- Project memakai HARGA (budget) + DURASI jam + rentang tanggal; tarif per jam
-- dihitung (price / hours), bukan disimpan. hourly_rate lama dihapus.

ALTER TABLE project
    ADD COLUMN price NUMERIC(14,2),
    ADD COLUMN hours NUMERIC(8,2);

ALTER TABLE project
    DROP COLUMN IF EXISTS hourly_rate;
