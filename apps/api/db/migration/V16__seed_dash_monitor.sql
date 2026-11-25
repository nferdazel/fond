-- V16__seed_dash_monitor.sql
-- Dash API (dash.qouver.com) is worth watching: /healthz answers 200 with a JSON
-- status body, so the prober's 2xx/3xx rule treats it as up.
-- ai.qouver.com is deliberately left out: every path answers 401 (text/plain),
-- which would pin it red and spam Telegram alerts.

INSERT INTO monitor (name, url, kind, interval_sec) VALUES
  ('Dash API', 'https://dash.qouver.com/healthz', 'http', 60)
ON CONFLICT (name) DO NOTHING;
