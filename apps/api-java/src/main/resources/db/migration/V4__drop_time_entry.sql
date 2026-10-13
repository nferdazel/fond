-- V4__drop_time_entry.sql
-- Time tracking dihapus dari fond (keputusan pemilik: cukup Client -> Project
-- -> Invoice; time entry tidak dipakai). Tabel dan datanya dihapus permanen.

DROP TABLE IF EXISTS time_entry;
