-- V3__time_entry_invoice_link.sql
-- Tautkan time entry ke invoice agar tidak tertagih dua kali.
-- Nullable: time entry yang belum ditagih punya invoice_id NULL.

ALTER TABLE time_entry
    ADD COLUMN invoice_id BIGINT REFERENCES invoice(id) ON DELETE SET NULL;

CREATE INDEX idx_time_entry_invoice ON time_entry(invoice_id);
