package com.qouver.fond.dashboard;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.math.BigDecimal;
import java.util.List;
import org.jooq.DSLContext;

/**
 * Akses data ringkasan (Overview) via jOOQ (resultQuery, SQL bertanda-tanya).
 * Tanpa aturan bisnis — orkestrasi ada di {@link SummaryService}.
 */
@ApplicationScoped
public class SummaryRepository {

    @Inject
    DSLContext dsl;

    public long countClients() {
        return count("SELECT count(*) FROM client");
    }

    public long countProjects() {
        return count("SELECT count(*) FROM project");
    }

    public long countInvoicesByStatus(String status) {
        Long n = dsl.resultQuery("SELECT count(*) FROM invoice WHERE status = ?", status)
                .fetchOne(0, Long.class);
        return n == null ? 0 : n;
    }

    public BigDecimal incomeIdr() {
        return money("SELECT COALESCE(SUM(amount_idr),0) FROM payment");
    }

    public List<SummaryService.ProjectRow> activeProjects() {
        return dsl.resultQuery("SELECT p.id, p.name, c.name AS client_name, p.status "
                        + "FROM project p JOIN client c ON c.id = p.client_id "
                        + "WHERE p.status <> 'done' ORDER BY p.name LIMIT 8")
                .fetch(r -> new SummaryService.ProjectRow(
                        r.get("id", Long.class), r.get("name", String.class),
                        r.get("client_name", String.class), r.get("status", String.class)));
    }

    public List<SummaryService.InvoiceRow> openInvoices() {
        return dsl.resultQuery("SELECT i.id, i.number, c.name AS client_name, i.status, i.currency, "
                        + "  (SELECT COALESCE(SUM(ii.amount),0) FROM invoice_item ii WHERE ii.invoice_id = i.id) AS subtotal "
                        + "FROM invoice i JOIN client c ON c.id = i.client_id "
                        + "WHERE i.status IN ('draft','sent') "
                        + "ORDER BY i.issued_at DESC LIMIT 8")
                .fetch(r -> new SummaryService.InvoiceRow(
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
