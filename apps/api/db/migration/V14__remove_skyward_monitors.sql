-- V14__remove_skyward_monitors.sql
-- Skyward dinonaktifkan 2026-11-04: container, image, hook, dan repo dihapus.
-- Hapus pemantauan HTTP-nya supaya tidak ada alarm Telegram untuk host yang
-- memang sudah tidak ada. check_result/incident/push_heartbeat ikut terhapus
-- lewat ON DELETE CASCADE.
DELETE FROM monitor WHERE name IN ('Skyward Web', 'Skyward API');
