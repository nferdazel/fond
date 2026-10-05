package com.qouver.fond.billing;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;
import org.jooq.Record;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

/**
 * Akses data pengeluaran via jOOQ (resultQuery).
 */
@ApplicationScoped
public class ExpenseRepository {

    @Inject
    DSLContext dsl;

    private static final String SELECT =
            "SELECT e.id, e.project_id, pr.name AS project_name, e.incurred_at, e.description, "
                    + "e.amount, e.currency, e.exchange_rate, e.amount_idr, e.created_at "
                    + "FROM expense e LEFT JOIN project pr ON pr.id = e.project_id ";

    public List<Expense> findAll(Long projectId) {
        String sql = SELECT
                + (projectId == null ? "" : "WHERE e.project_id = ? ")
                + "ORDER BY e.incurred_at DESC, e.id DESC";
        var q = projectId == null ? dsl.resultQuery(sql) : dsl.resultQuery(sql, projectId);
        return q.fetch().map(ExpenseRepository::map);
    }

    public Optional<Expense> findById(long id) {
        return dsl.resultQuery(SELECT + "WHERE e.id = ?", id)
                .fetchOptional().map(ExpenseRepository::map);
    }

    public long create(Long projectId, LocalDate incurredAt, String description, BigDecimal amount,
                       String currency, BigDecimal exchangeRate, BigDecimal amountIdr) {
        Long id = dsl.resultQuery(
                        "INSERT INTO expense (project_id, incurred_at, description, amount, currency, "
                                + "exchange_rate, amount_idr) VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id",
                        projectId, java.sql.Date.valueOf(incurredAt), description, amount, currency,
                        exchangeRate, amountIdr)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat expense");
        }
        return id;
    }

    public boolean update(long id, Long projectId, LocalDate incurredAt, String description,
                          BigDecimal amount, String currency, BigDecimal exchangeRate,
                          BigDecimal amountIdr) {
        return dsl.resultQuery(
                        "UPDATE expense SET project_id = ?, incurred_at = ?, description = ?, amount = ?, "
                                + "currency = ?, exchange_rate = ?, amount_idr = ? WHERE id = ?",
                        projectId, java.sql.Date.valueOf(incurredAt), description, amount, currency,
                        exchangeRate, amountIdr, id)
                .execute() > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM expense WHERE id = ?", id).execute() > 0;
    }

    private static Expense map(Record r) {
        return new Expense(
                r.get("id", Long.class),
                r.get("project_id", Long.class),
                r.get("project_name", String.class),
                r.get("incurred_at", LocalDate.class),
                r.get("description", String.class),
                r.get("amount", BigDecimal.class),
                r.get("currency", String.class),
                r.get("exchange_rate", BigDecimal.class),
                r.get("amount_idr", BigDecimal.class),
                r.get("created_at", OffsetDateTime.class));
    }
}
