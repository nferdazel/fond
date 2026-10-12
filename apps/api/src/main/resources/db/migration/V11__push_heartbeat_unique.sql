-- V11__push_heartbeat_unique.sql
-- F09: satu token per monitor push + backfill token yang belum ada.
-- Sebelumnya push_heartbeat.monitor_id tidak UNIQUE, sehingga GET statuses()
-- (yang dulu melakukan get-or-create) bisa menghasilkan token ganda.

-- 1) Backfill token untuk monitor push yang belum punya (idempoten).
INSERT INTO push_heartbeat (monitor_id, token)
SELECT m.id, replace(gen_random_uuid()::text, '-', '')
FROM monitor m
WHERE m.kind = 'push'
  AND NOT EXISTS (SELECT 1 FROM push_heartbeat h WHERE h.monitor_id = m.id);

-- 2) Dedupe: bila ada token ganda (akibat race lama), simpan satu per monitor.
DELETE FROM push_heartbeat h
USING push_heartbeat keep
WHERE h.monitor_id = keep.monitor_id AND h.id > keep.id;

-- 3) Kunci: tepat satu token per monitor.
ALTER TABLE push_heartbeat
    ADD CONSTRAINT uq_push_heartbeat_monitor UNIQUE (monitor_id);
