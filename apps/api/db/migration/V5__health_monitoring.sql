-- V5__health_monitoring.sql
-- Monitoring ala Uptime Kuma di dalam fond: target, hasil cek, dan insiden.
-- Tujuannya menggantikan Kuma bertahap (fond cek sendiri via scheduler).

-- Target yang dipantau (setara "monitor" Kuma).
CREATE TABLE monitor (
    id            BIGSERIAL PRIMARY KEY,
    name          TEXT NOT NULL UNIQUE,
    url           TEXT NOT NULL,               -- URL yang dicek (http) atau label (push)
    kind          TEXT NOT NULL DEFAULT 'http',-- http | push
    interval_sec  INTEGER NOT NULL DEFAULT 60,
    active        BOOLEAN NOT NULL DEFAULT true,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Hasil tiap pemeriksaan (riwayat). Dibersihkan berkala (retensi).
CREATE TABLE check_result (
    id            BIGSERIAL PRIMARY KEY,
    monitor_id    BIGINT NOT NULL REFERENCES monitor(id) ON DELETE CASCADE,
    checked_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    up            BOOLEAN NOT NULL,
    status_code   INTEGER,
    latency_ms    INTEGER,
    error         TEXT
);
CREATE INDEX idx_check_result_monitor_time ON check_result(monitor_id, checked_at DESC);

-- Insiden: satu baris saat DOWN mulai, ditutup saat UP kembali.
CREATE TABLE incident (
    id            BIGSERIAL PRIMARY KEY,
    monitor_id    BIGINT NOT NULL REFERENCES monitor(id) ON DELETE CASCADE,
    started_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    resolved_at   TIMESTAMPTZ,
    cause         TEXT
);
CREATE INDEX idx_incident_monitor ON incident(monitor_id, started_at DESC);

-- Push heartbeat (ganti push monitor Kuma: system-health, backup).
CREATE TABLE push_heartbeat (
    id            BIGSERIAL PRIMARY KEY,
    monitor_id    BIGINT NOT NULL REFERENCES monitor(id) ON DELETE CASCADE,
    token         TEXT NOT NULL UNIQUE,
    last_seen_at  TIMESTAMPTZ,
    note          TEXT
);
