-- V7__seed_tcp_monitor.sql
-- Monitor TCP: konektivitas Postgres dari fond-api (nama container, network qouver).
-- Skyward API & Webhook (host-only) tidak dipantau TCP dari container fond;
-- keduanya tercakup via monitor HTTP publik (Skyward) / tidak diekspos (Webhook).

INSERT INTO monitor (name, url, kind, interval_sec) VALUES
  ('Postgres TCP', 'qouver-postgres:5432', 'tcp', 60)
ON CONFLICT (name) DO NOTHING;
