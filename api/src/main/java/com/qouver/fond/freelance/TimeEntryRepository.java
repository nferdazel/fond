package com.qouver.fond.freelance;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;
import org.jooq.Record;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

/**
 * Akses data time entry via jOOQ (resultQuery).
 */
@ApplicationScoped
public class TimeEntryRepository {

    private static final String BASE_SELECT =
            "SELECT t.id, t.project_id, p.name AS project_name, t.work_date, t.minutes, "
                    + "t.description, t.billable, t.created_at "
                    + "FROM time_entry t JOIN project p ON p.id = t.project_id ";

    @Inject
    DSLContext dsl;

    public List<TimeEntry> findAll(Long projectId) {
        String sql = BASE_SELECT
                + (projectId == null ? "" : "WHERE t.project_id = ? ")
                + "ORDER BY t.work_date DESC, t.id DESC";
        var q = projectId == null
                ? dsl.resultQuery(sql)
                : dsl.resultQuery(sql, projectId);
        return q.fetch().map(TimeEntryRepository::map);
    }

    public Optional<TimeEntry> findById(long id) {
        return dsl.resultQuery(BASE_SELECT + "WHERE t.id = ?", id)
                .fetchOptional().map(TimeEntryRepository::map);
    }

    /**
     * Baris siap tagih untuk klien: billable dan belum ditautkan ke invoice.
     * Mengembalikan (id, nama project, tarif, mata uang, menit).
     */
    public List<BillableRow> findBillableByClient(long clientId) {
        return dsl.resultQuery(
                        "SELECT t.id, p.id AS project_id, p.name AS project_name, p.hourly_rate, "
                                + "p.currency, t.minutes, t.work_date "
                                + "FROM time_entry t JOIN project p ON p.id = t.project_id "
                                + "WHERE p.client_id = ? AND t.billable = true AND t.invoice_id IS NULL "
                                + "ORDER BY p.name, t.work_date",
                        clientId)
                .fetch(r -> new BillableRow(
                        r.get("id", Long.class),
                        r.get("project_id", Long.class),
                        r.get("project_name", String.class),
                        r.get("hourly_rate", java.math.BigDecimal.class),
                        r.get("currency", String.class),
                        r.get("minutes", Integer.class)));
    }

    /** Tandai time entry sebagai sudah ditagih. */
    public void linkToInvoice(java.util.List<Long> timeEntryIds, long invoiceId) {
        for (Long id : timeEntryIds) {
            dsl.resultQuery("UPDATE time_entry SET invoice_id = ? WHERE id = ?", invoiceId, id)
                    .execute();
        }
    }

    public void unlinkFromInvoice(long invoiceId) {
        dsl.resultQuery("UPDATE time_entry SET invoice_id = NULL WHERE invoice_id = ?", invoiceId)
                .execute();
    }

    /** Proyeksi baris siap tagih. */
    public record BillableRow(long timeEntryId, long projectId, String projectName,
                              java.math.BigDecimal hourlyRate, String currency, int minutes) {
    }

    public long create(long projectId, LocalDate workDate, int minutes,
                       String description, boolean billable) {
        Long id = dsl.resultQuery(
                        "INSERT INTO time_entry (project_id, work_date, minutes, description, billable) "
                                + "VALUES (?, ?, ?, ?, ?) RETURNING id",
                        projectId, java.sql.Date.valueOf(workDate), minutes, description, billable)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat time entry");
        }
        return id;
    }

    public boolean update(long id, long projectId, LocalDate workDate, int minutes,
                          String description, boolean billable) {
        int rows = dsl.resultQuery(
                        "UPDATE time_entry SET project_id = ?, work_date = ?, minutes = ?, "
                                + "description = ?, billable = ? WHERE id = ?",
                        projectId, java.sql.Date.valueOf(workDate), minutes, description, billable, id)
                .execute();
        return rows > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM time_entry WHERE id = ?", id).execute() > 0;
    }

    /** Apakah time entry sudah ditautkan ke invoice. */
    public boolean isLinkedToInvoice(long id) {
        Integer one = dsl.resultQuery(
                        "SELECT 1 FROM time_entry WHERE id = ? AND invoice_id IS NOT NULL", id)
                .fetchOne(0, Integer.class);
        return one != null;
    }

    private static TimeEntry map(Record r) {
        return new TimeEntry(
                r.get("id", Long.class),
                r.get("project_id", Long.class),
                r.get("project_name", String.class),
                r.get("work_date", LocalDate.class),
                r.get("minutes", Integer.class),
                r.get("description", String.class),
                Boolean.TRUE.equals(r.get("billable", Boolean.class)),
                r.get("created_at", OffsetDateTime.class));
    }
}
