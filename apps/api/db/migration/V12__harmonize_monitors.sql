-- V12__harmonize_monitors.sql
-- Harmonisasi nama dan entri monitor agar terstruktur seragam:
-- Frontend (Web), Backend (API), dan Infrastruktur.

-- 1. Hapus entri berlebih / usang
DELETE FROM monitor WHERE name = 'Qouver WWW';

-- 2. Harmonisasi nama & URL entri yang sudah ada
UPDATE monitor
SET name = 'KRAN Web'
WHERE name = 'CBS Web';

UPDATE monitor
SET name = 'KRAN API', url = 'https://cbs.qouver.com/healthz'
WHERE name = 'CBS API Health';

UPDATE monitor
SET name = 'SDS API', url = 'https://api.qouver.com/sds/health'
WHERE name = 'SDS API Health';

UPDATE monitor
SET name = 'Postgres Database'
WHERE name = 'Postgres TCP';

UPDATE monitor
SET name = 'Host System Health'
WHERE name = 'System Health';

-- 3. Tambah monitor API yang belum ada
INSERT INTO monitor (name, url, kind, interval_sec) VALUES
  ('Qouver API',  'https://qouver.com/healthz',         'http', 60),
  ('Skyward API', 'https://api.qouver.com/skyward/healthz', 'http', 60)
ON CONFLICT (name) DO UPDATE SET url = EXCLUDED.url;

-- 4. Pastikan monitor push infrastruktur ada (untuk instalasi baru)
INSERT INTO monitor (name, url, kind, interval_sec) VALUES
  ('Host System Health', 'internal', 'push', 300),
  ('Postgres Backup',    'internal', 'push', 86400)
ON CONFLICT (name) DO NOTHING;

-- 5. Backfill token heartbeat untuk monitor push baru bila belum ada
INSERT INTO push_heartbeat (monitor_id, token)
SELECT m.id, replace(gen_random_uuid()::text, '-', '')
FROM monitor m
WHERE m.kind = 'push'
  AND NOT EXISTS (SELECT 1 FROM push_heartbeat h WHERE h.monitor_id = m.id);
