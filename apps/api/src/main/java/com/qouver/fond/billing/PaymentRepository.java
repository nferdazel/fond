package com.qouver.fond.billing;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import org.jooq.DSLContext;
import org.jooq.Record;

/**
 * Akses data pembayaran via jOOQ (resultQuery).
 */
@ApplicationScoped
public class PaymentRepository {

    @Inject
    DSLContext dsl;

    private static final String SELECT = "SELECT p.id, p.invoice_id, i.number AS invoice_number, p.paid_at, p.amount, "
            + "p.currency, p.exchange_rate, p.amount_idr, p.method, p.note, p.created_at "
            + "FROM payment p LEFT JOIN invoice i ON i.id = p.invoice_id ";

    public List<Payment> findAll() {
        return dsl.resultQuery(SELECT + "ORDER BY p.paid_at DESC, p.id DESC")
                .fetch()
                .map(PaymentRepository::map);
    }

    public List<Payment> findByInvoice(long invoiceId) {
        return dsl.resultQuery(SELECT + "WHERE p.invoice_id = ? ORDER BY p.paid_at, p.id", invoiceId)
                .fetch()
                .map(PaymentRepository::map);
    }

    public Optional<Payment> findById(long id) {
        return dsl.resultQuery(SELECT + "WHERE p.id = ?", id).fetchOptional().map(PaymentRepository::map);
    }

    /**
     * Total dibayar untuk satu invoice, dalam IDR (memakai amount_idr yang sudah
     * dibekukan saat transaksi). Dipakai untuk sinkronisasi status lintas mata uang.
     */
    public BigDecimal totalPaidIdrForInvoice(long invoiceId) {
        BigDecimal total = dsl.resultQuery(
                        "SELECT COALESCE(SUM(amount_idr), 0) AS t FROM payment WHERE invoice_id = ?", invoiceId)
                .fetchOne("t", BigDecimal.class);
        return total == null ? BigDecimal.ZERO : total;
    }

    public long create(
            Long invoiceId,
            LocalDate paidAt,
            BigDecimal amount,
            String currency,
            BigDecimal exchangeRate,
            BigDecimal amountIdr,
            String method,
            String note) {
        Long id = dsl.resultQuery(
                        "INSERT INTO payment (invoice_id, paid_at, amount, currency, exchange_rate, "
                                + "amount_idr, method, note) VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
                        invoiceId,
                        java.sql.Date.valueOf(paidAt),
                        amount,
                        currency,
                        exchangeRate,
                        amountIdr,
                        method,
                        note)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat payment");
        }
        return id;
    }

    public boolean update(
            long id,
            Long invoiceId,
            LocalDate paidAt,
            BigDecimal amount,
            String currency,
            BigDecimal exchangeRate,
            BigDecimal amountIdr,
            String method,
            String note) {
        return dsl.resultQuery(
                                "UPDATE payment SET invoice_id = ?, paid_at = ?, amount = ?, currency = ?, "
                                        + "exchange_rate = ?, amount_idr = ?, method = ?, note = ? WHERE id = ?",
                                invoiceId,
                                java.sql.Date.valueOf(paidAt),
                                amount,
                                currency,
                                exchangeRate,
                                amountIdr,
                                method,
                                note,
                                id)
                        .execute()
                > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM payment WHERE id = ?", id).execute() > 0;
    }

    private static Payment map(Record r) {
        return new Payment(
                r.get("id", Long.class),
                r.get("invoice_id", Long.class),
                r.get("invoice_number", String.class),
                r.get("paid_at", LocalDate.class),
                r.get("amount", BigDecimal.class),
                r.get("currency", String.class),
                r.get("exchange_rate", BigDecimal.class),
                r.get("amount_idr", BigDecimal.class),
                r.get("method", String.class),
                r.get("note", String.class),
                r.get("created_at", OffsetDateTime.class));
    }
}
