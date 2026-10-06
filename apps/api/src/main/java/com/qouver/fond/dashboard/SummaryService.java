package com.qouver.fond.dashboard;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;
import org.jooq.Record;

import java.math.BigDecimal;
import java.util.List;

/**
 * Data untuk Overview (command center): angka ringkasan + daftar yang butuh
 * perhatian (project aktif, invoice belum lunas). Dihitung di DB.
 */
@ApplicationScoped
public class SummaryService {

    @Inject
    DSLContext dsl;

    public record ProjectRow(long id, String name, String clientName, String status) {
    }

    public record InvoiceRow(long id, String number, String clientName, String status,
                             BigDecimal total, String currency) {
    }

    public record Summary(
            long clients,
            long projects,
            long invoicesDraft,
            long invoicesSent,
            long invoicesPaid,
            BigDecimal incomeIdr,
            List<ProjectRow> activeProjects,
            List<InvoiceRow> openInvoices) {
    }

    public Summary get() {
        return new Summary(
                count("SELECT count(*) FROM client"),
                count("SELECT count(*) FROM project"),
                count("SELECT count(*) FROM invoice WHERE status = 'draft'"),
                count("SELECT count(*) FROM invoice WHERE status = 'sent'"),
                count("SELECT count(*) FROM invoice WHERE status = 'paid'"),
                money("SELECT COALESCE(SUM(amount_idr),0) FROM payment"),
                activeProjects(),
                openInvoices());
    }

    private List<ProjectRow> activeProjects() {
        return dsl.resultQuery(
                        "SELECT p.id, p.name, c.name AS client_name, p.status "
                                + "FROM project p JOIN client c ON c.id = p.client_id "
                                + "WHERE p.status <> 'done' ORDER BY p.name LIMIT 8")
                .fetch(r -> new ProjectRow(
                        r.get("id", Long.class), r.get("name", String.class),
                        r.get("client_name", String.class), r.get("status", String.class)));
    }

    private List<InvoiceRow> openInvoices() {
        return dsl.resultQuery(
                        "SELECT i.id, i.number, c.name AS client_name, i.status, i.currency, "
                                + "  (SELECT COALESCE(SUM(ii.amount),0) FROM invoice_item ii WHERE ii.invoice_id = i.id) AS subtotal "
                                + "FROM invoice i JOIN client c ON c.id = i.client_id "
                                + "WHERE i.status IN ('draft','sent') "
                                + "ORDER BY i.issued_at DESC LIMIT 8")
                .fetch(r -> new InvoiceRow(
                        r.get("id", Long.class), r.get("number", String.class),
                        r.get("client_name", String.class), r.get("status", String.class),
                        r.get("subtotal", BigDecimal.class), r.get("currency", String.class)));
    }


    private long count(String sql) {
        Long n = dsl.resultQuery(sql).fetchOne(0, Long.class);
        return n == null ? 0 : n;
    }

    private BigDecimal money(String sql) {
        BigDecimal v = dsl.resultQuery(sql).fetchOne(0, BigDecimal.class);
        return v == null ? BigDecimal.ZERO : v;
    }
}
