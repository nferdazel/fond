-- V1__init.sql — skema awal fond
-- Basis: PostgreSQL. Semua nilai uang menyimpan amount + currency + exchange_rate + amount_idr.

-- ── Klien ──
CREATE TABLE client (
    id            BIGSERIAL PRIMARY KEY,
    name          TEXT NOT NULL,
    email         TEXT,
    phone         TEXT,
    address       TEXT,
    tax_id        TEXT,                      -- NPWP bila ada
    default_currency CHAR(3) NOT NULL DEFAULT 'IDR',
    notes         TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ── Project ──
CREATE TABLE project (
    id            BIGSERIAL PRIMARY KEY,
    client_id     BIGINT NOT NULL REFERENCES client(id),
    name          TEXT NOT NULL,
    status        TEXT NOT NULL DEFAULT 'active',   -- active|paused|done
    hourly_rate   NUMERIC(14,2),                    -- bila berbasis jam
    currency      CHAR(3) NOT NULL DEFAULT 'IDR',
    started_at    DATE,
    ended_at      DATE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ── Time entry (dasar tagihan) ──
CREATE TABLE time_entry (
    id            BIGSERIAL PRIMARY KEY,
    project_id    BIGINT NOT NULL REFERENCES project(id),
    work_date     DATE NOT NULL,
    minutes       INTEGER NOT NULL CHECK (minutes > 0),
    description   TEXT,
    billable      BOOLEAN NOT NULL DEFAULT true,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ── Invoice ──
CREATE TABLE invoice (
    id             BIGSERIAL PRIMARY KEY,
    client_id      BIGINT NOT NULL REFERENCES client(id),
    number         TEXT NOT NULL UNIQUE,            -- INV-<tahun>-<urut>
    status         TEXT NOT NULL DEFAULT 'draft',   -- draft|sent|paid|void
    currency       CHAR(3) NOT NULL,
    exchange_rate  NUMERIC(18,6) NOT NULL DEFAULT 1,
    issued_at      DATE NOT NULL DEFAULT CURRENT_DATE,
    due_days       INTEGER NOT NULL DEFAULT 14,
    tax_rate       NUMERIC(6,4) NOT NULL DEFAULT 0, -- 0 = non-PKP
    notes          TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE invoice_item (
    id             BIGSERIAL PRIMARY KEY,
    invoice_id     BIGINT NOT NULL REFERENCES invoice(id) ON DELETE CASCADE,
    description    TEXT NOT NULL,
    quantity       NUMERIC(12,2) NOT NULL DEFAULT 1,
    unit_price     NUMERIC(14,2) NOT NULL,
    amount         NUMERIC(14,2) NOT NULL,          -- quantity * unit_price
    sort_order     INTEGER NOT NULL DEFAULT 0
);

-- ── Pembayaran & pengeluaran ──
CREATE TABLE payment (
    id             BIGSERIAL PRIMARY KEY,
    invoice_id     BIGINT REFERENCES invoice(id),
    paid_at        DATE NOT NULL,
    amount         NUMERIC(14,2) NOT NULL,
    currency       CHAR(3) NOT NULL,
    exchange_rate  NUMERIC(18,6) NOT NULL DEFAULT 1,
    amount_idr     NUMERIC(16,2) NOT NULL,          -- di-freeze saat transaksi
    method         TEXT,
    note           TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE expense (
    id             BIGSERIAL PRIMARY KEY,
    project_id     BIGINT REFERENCES project(id),
    incurred_at    DATE NOT NULL,
    description    TEXT NOT NULL,
    amount         NUMERIC(14,2) NOT NULL,
    currency       CHAR(3) NOT NULL,
    exchange_rate  NUMERIC(18,6) NOT NULL DEFAULT 1,
    amount_idr     NUMERIC(16,2) NOT NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ── Indeks dasar ──
CREATE INDEX idx_time_entry_project ON time_entry(project_id);
CREATE INDEX idx_invoice_client ON invoice(client_id);
CREATE INDEX idx_invoice_item_invoice ON invoice_item(invoice_id);
CREATE INDEX idx_payment_invoice ON payment(invoice_id);
