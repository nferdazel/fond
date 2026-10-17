-- Audit F38: invoice yang status tersimpannya tak konsisten dengan pembayaran.
-- Baca-saja (SELECT). Jalankan:
--   psql -U fond_app -d fond -f apps/api/db/scripts/audit-invoice-status.sql
--
-- Latar: bug F01 membandingkan total bayar (IDR) dengan total tagihan TANPA
-- konversi kurs, sehingga invoice valas bisa salah ditandai `paid`.
-- Status turunan: paid bila total_bayar_idr >= total_idr; partial bila > 0; else sent.
-- invoice draft/void tidak diturunkan (status manual).
-- Baris yang muncul = perlu ditinjau manual (skrip ini TIDAK mengubah data).

WITH agg AS (
    SELECT i.id,
           i.number,
           i.status,
           i.currency,
           i.tax_rate,
           COALESCE(NULLIF(i.exchange_rate, 0), 1) AS rate,
           COALESCE(SUM(ii.amount), 0)::numeric(14, 2) AS subtotal,
           COALESCE((SELECT SUM(p.amount_idr) FROM payment p WHERE p.invoice_id = i.id), 0)::numeric(14, 2) AS paid_idr
      FROM invoice i
      LEFT JOIN invoice_item ii ON ii.invoice_id = i.id
     GROUP BY i.id
), calc AS (
    SELECT id,
           number,
           status,
           currency,
           subtotal,
           paid_idr,
           (subtotal + ROUND(subtotal * COALESCE(tax_rate, 0), 2))::numeric(14, 2) AS total,
           ((subtotal + ROUND(subtotal * COALESCE(tax_rate, 0), 2)) * rate)::numeric(14, 2) AS total_idr
      FROM agg
)
SELECT id,
       number,
       currency,
       status AS status_tersimpan,
       total,
       total_idr,
       paid_idr,
       CASE
           WHEN paid_idr >= total_idr THEN 'paid'
           WHEN paid_idr > 0 THEN 'partial'
           ELSE 'sent'
       END AS status_turunan
  FROM calc
 WHERE status NOT IN ('draft', 'void')
   AND status <> CASE
           WHEN paid_idr >= total_idr THEN 'paid'
           WHEN paid_idr > 0 THEN 'partial'
           ELSE 'sent'
       END
 ORDER BY id;
