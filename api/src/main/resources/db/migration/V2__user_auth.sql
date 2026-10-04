-- V2__user_auth.sql — pengguna aplikasi & sesi
-- Multi-user sejak awal (owner + kolaborator). Password disimpan sebagai hash.

CREATE TABLE app_user (
    id            BIGSERIAL PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE,
    display_name  TEXT NOT NULL,
    email         TEXT,
    password_hash TEXT NOT NULL,            -- bcrypt
    role          TEXT NOT NULL DEFAULT 'viewer',  -- owner|staff|viewer
    active        BOOLEAN NOT NULL DEFAULT true,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Sesi login. Token disimpan ter-hash (jangan simpan token mentah).
CREATE TABLE user_session (
    id          BIGSERIAL PRIMARY KEY,
    user_id     BIGINT NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    token_hash  TEXT NOT NULL UNIQUE,       -- sha256(token)
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at  TIMESTAMPTZ NOT NULL,
    last_seen_at TIMESTAMPTZ
);

CREATE INDEX idx_user_session_user ON user_session(user_id);
CREATE INDEX idx_user_session_expires ON user_session(expires_at);
