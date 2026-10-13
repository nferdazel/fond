-- V10__invoice_project.sql
-- Invoice ditautkan ke project (opsional). Memungkinkan melacak invoice per
-- project dan mengisi item awal dari harga project.

ALTER TABLE invoice
    ADD COLUMN project_id BIGINT REFERENCES project(id) ON DELETE SET NULL;

CREATE INDEX idx_invoice_project ON invoice(project_id);
