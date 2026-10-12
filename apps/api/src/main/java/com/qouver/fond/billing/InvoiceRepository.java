package com.qouver.fond.billing;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;
import org.jooq.DSLContext;
import org.jooq.Record;

/**
 * Akses data invoice via jOOQ (resultQuery).
 */
@ApplicationScoped
public class InvoiceRepository {

    @Inject
    DSLContext dsl;

    private static final String INVOICE_COLUMNS =
            "i.id, i.client_id, c.name AS client_name, i.project_id, p.name AS project_name, "
                    + "i.number, i.status, i.currency, i.exchange_rate, i.issued_at, "
                    + "i.due_days, i.tax_rate, i.notes, i.created_at";

    public List<Invoice> findAll() {
        // Header dulu, baru item: header+item invoice di-commit atomik, jadi urutan
        // ini menghindari invoice "tanpa item" pada jendela race (list() bukan @Transactional).
        var headers = dsl.resultQuery(
                        "SELECT " + INVOICE_COLUMNS + " FROM invoice i JOIN client c ON c.id = i.client_id "
                                + "LEFT JOIN project p ON p.id = i.project_id "
                                + "ORDER BY i.issued_at DESC, i.id DESC")
                .fetch();
        // Ambil semua item sekaligus (hindari N+1), kelompokkan per invoice_id.
        Map<Long, List<InvoiceItem>> itemsByInvoice = dsl
                .resultQuery("SELECT invoice_id, id, description, quantity, unit_price, amount, sort_order "
                        + "FROM invoice_item ORDER BY invoice_id, sort_order, id")
                .fetch()
                .stream()
                .collect(Collectors.groupingBy(
                        r -> r.get("invoice_id", Long.class),
                        Collectors.mapping(InvoiceRepository::mapItem, Collectors.toList())));
        return headers.map(r -> mapHeader(r, itemsByInvoice.getOrDefault(r.get("id", Long.class), List.of())));
    }

    public Optional<Invoice> findById(long id) {
        var header = dsl.resultQuery(
                        "SELECT " + INVOICE_COLUMNS + " FROM invoice i JOIN client c ON c.id = i.client_id "
                                + "LEFT JOIN project p ON p.id = i.project_id WHERE i.id = ?",
                        id)
                .fetchOptional();
        if (header.isEmpty()) {
            return Optional.empty();
        }
        return Optional.of(mapHeader(header.get(), findItems(id)));
    }

    public List<InvoiceItem> findItems(long invoiceId) {
        return dsl.resultQuery(
                        "SELECT id, description, quantity, unit_price, amount, sort_order "
                                + "FROM invoice_item WHERE invoice_id = ? ORDER BY sort_order, id",
                        invoiceId)
                .fetch()
                .map(InvoiceRepository::mapItem);
    }

    /**
     * Nomor urut berikutnya untuk tahun berjalan. Dipanggil dalam transaksi;
     * UNIQUE constraint pada `number` menjaga dari tabrakan.
     */
    public int nextSequence(String year) {
        Integer max = dsl.resultQuery(
                        "SELECT COALESCE(MAX(CAST(split_part(number, '-', 3) AS INTEGER)), 0) AS n "
                                + "FROM invoice WHERE number LIKE ?",
                        "INV-" + year + "-%")
                .fetchOne("n", Integer.class);
        return (max == null ? 0 : max) + 1;
    }

    public long createHeader(
            long clientId,
            Long projectId,
            String number,
            String currency,
            BigDecimal exchangeRate,
            LocalDate issuedAt,
            int dueDays,
            BigDecimal taxRate,
            String notes) {
        Long id = dsl.resultQuery(
                        "INSERT INTO invoice (client_id, project_id, number, currency, exchange_rate, issued_at, "
                                + "due_days, tax_rate, notes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
                        clientId,
                        projectId,
                        number,
                        currency,
                        exchangeRate,
                        java.sql.Date.valueOf(issuedAt == null ? LocalDate.now() : issuedAt),
                        dueDays,
                        taxRate,
                        notes)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat invoice");
        }
        return id;
    }

    public void createItem(
            long invoiceId,
            String description,
            BigDecimal quantity,
            BigDecimal unitPrice,
            BigDecimal amount,
            int sortOrder) {
        dsl.resultQuery(
                        "INSERT INTO invoice_item (invoice_id, description, quantity, unit_price, amount, sort_order) "
                                + "VALUES (?, ?, ?, ?, ?, ?)",
                        invoiceId,
                        description,
                        quantity,
                        unitPrice,
                        amount,
                        sortOrder)
                .execute();
    }

    public void deleteItems(long invoiceId) {
        dsl.resultQuery("DELETE FROM invoice_item WHERE invoice_id = ?", invoiceId)
                .execute();
    }

    public boolean updateHeader(
            long id,
            long clientId,
            Long projectId,
            String currency,
            BigDecimal exchangeRate,
            LocalDate issuedAt,
            int dueDays,
            BigDecimal taxRate,
            String notes) {
        int rows = dsl.resultQuery(
                        "UPDATE invoice SET client_id = ?, project_id = ?, currency = ?, exchange_rate = ?, issued_at = ?, "
                                + "due_days = ?, tax_rate = ?, notes = ? WHERE id = ?",
                        clientId,
                        projectId,
                        currency,
                        exchangeRate,
                        java.sql.Date.valueOf(issuedAt == null ? LocalDate.now() : issuedAt),
                        dueDays,
                        taxRate,
                        notes,
                        id)
                .execute();
        return rows > 0;
    }

    public boolean updateStatus(long id, String status) {
        return dsl.resultQuery("UPDATE invoice SET status = ? WHERE id = ?", status, id)
                        .execute()
                > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM invoice WHERE id = ?", id).execute() > 0;
    }

    // ── mapping ──

    private static Invoice mapHeader(Record r, List<InvoiceItem> items) {
        String status = r.get("status", String.class);
        LocalDate issuedAt = r.get("issued_at", LocalDate.class);
        Integer dueDays = r.get("due_days", Integer.class);
        BigDecimal taxRate = r.get("tax_rate", BigDecimal.class);
        // Turunan dihitung di sini agar jalur list (findAll) juga benar, bukan hanya detail.
        BigDecimal subtotal = InvoiceMath.subtotal(items);
        BigDecimal tax = InvoiceMath.tax(subtotal, taxRate);
        BigDecimal total = InvoiceMath.total(subtotal, tax);
        boolean overdue = "sent".equals(status)
                && issuedAt != null
                && dueDays != null
                && issuedAt.plusDays(dueDays).isBefore(LocalDate.now());
        return new Invoice(
                r.get("id", Long.class),
                r.get("client_id", Long.class),
                r.get("client_name", String.class),
                r.get("project_id", Long.class),
                r.get("project_name", String.class),
                r.get("number", String.class),
                status,
                r.get("currency", String.class),
                r.get("exchange_rate", BigDecimal.class),
                issuedAt,
                dueDays == null ? 0 : dueDays,
                taxRate,
                r.get("notes", String.class),
                r.get("created_at", OffsetDateTime.class),
                subtotal,
                tax,
                total,
                overdue,
                items);
    }

    private static InvoiceItem mapItem(Record r) {
        return new InvoiceItem(
                r.get("id", Long.class),
                r.get("description", String.class),
                r.get("quantity", BigDecimal.class),
                r.get("unit_price", BigDecimal.class),
                r.get("amount", BigDecimal.class),
                r.get("sort_order", Integer.class));
    }
}
