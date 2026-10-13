-- V6__seed_monitors.sql
-- Pindahkan daftar monitor Uptime Kuma ke fond (migrasi bertahap).
-- URL mengikuti cara Kuma memantau (URL publik / port host).

INSERT INTO monitor (name, url, kind, interval_sec) VALUES
  ('Qouver Web',        'https://qouver.com',                     'http', 60),
  ('Qouver WWW',        'https://www.qouver.com',                 'http', 60),
  ('SDS Web',           'https://sds.qouver.com',                 'http', 60),
  ('SDS API Health',    'https://api.qouver.com/sds/health',      'http', 60),
  ('Majadu API',        'https://api.qouver.com/majadu/healthz',  'http', 60),
  ('Skyward Web',       'https://skyward.qouver.com',             'http', 60),
  ('CBS Web',           'https://cbs.qouver.com',                 'http', 60),
  ('CBS API Health',    'https://api.qouver.com/cbs/healthz',     'http', 60),
  ('Fond Web',          'https://fond.qouver.com',                'http', 60),
  ('Fond API',          'https://fond.qouver.com/api/ping',       'http', 60)
;
