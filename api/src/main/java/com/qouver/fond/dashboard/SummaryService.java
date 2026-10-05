package com.qouver.fond.dashboard;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;

import java.math.BigDecimal;

/**
 * Angka ringkasan untuk dashboard (dihitung di DB, bukan di klien).
 */
@ApplicationScoped
public class SummaryService {

    @Inject
    DSLContext dsl;

    public record Summary(
            long clients,
            long projects,
            long timeEntries,
            long unbilledEntries,
            long invoicesDraft,
            long invoicesSent,
            long invoicesPaid,
            long expenses,
            BigDecimal incomeIdr,
            BigDecimal expenseIdr) {
    }

    public Summary get() {
        return new Summary(
                count("SELECT count(*) FROM client"),
                count("SELECT count(*) FROM project"),
                count("SELECT count(*) FROM time_entry"),
                count("SELECT count(*) FROM time_entry WHERE billable = true AND invoice_id IS NULL"),
                count("SELECT count(*) FROM invoice WHERE status = 'draft'"),
                count("SELECT count(*) FROM invoice WHERE status = 'sent'"),
                count("SELECT count(*) FROM invoice WHERE status = 'paid'"),
                count("SELECT count(*) FROM expense"),
                money("SELECT COALESCE(SUM(amount_idr),0) FROM payment"),
                money("SELECT COALESCE(SUM(amount_idr),0) FROM expense"));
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
