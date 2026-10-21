-- V13: Indeks performa untuk relasi foreign key dan rentang retensi.
--
-- 1. project(client_id): mempercepat SELECT project WHERE client_id = ?
--    serta mempercepat verifikasi referential integrity saat DELETE client.
-- 2. check_result(checked_at): mempercepat purgeOldChecks harian tanpa
--    melakukan sequential scan pada tabel monitor check_result.
-- 3. invoice(status): mempercepat filter status invoice dan agregasi summary.

CREATE INDEX IF NOT EXISTS idx_project_client ON project(client_id);
CREATE INDEX IF NOT EXISTS idx_check_result_checked_at ON check_result(checked_at);
CREATE INDEX IF NOT EXISTS idx_invoice_status ON invoice(status);
