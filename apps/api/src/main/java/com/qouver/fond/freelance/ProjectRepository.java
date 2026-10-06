package com.qouver.fond.freelance;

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
 * Akses data project via jOOQ (resultQuery, SQL bertanda-tanya).
 */
@ApplicationScoped
public class ProjectRepository {

    private static final String BASE_SELECT =
            "SELECT p.id, p.client_id, c.name AS client_name, p.name, p.status, "
                    + "p.price, p.hours, p.currency, p.started_at, p.ended_at, p.created_at "
                    + "FROM project p JOIN client c ON c.id = p.client_id ";

    @Inject
    DSLContext dsl;

    public List<Project> findAll() {
        return dsl.resultQuery(BASE_SELECT + "ORDER BY p.name")
                .fetch().map(ProjectRepository::map);
    }

    public List<Project> findByClient(long clientId) {
        return dsl.resultQuery(BASE_SELECT + "WHERE p.client_id = ? ORDER BY p.name", clientId)
                .fetch().map(ProjectRepository::map);
    }

    public Optional<Project> findById(long id) {
        return dsl.resultQuery(BASE_SELECT + "WHERE p.id = ?", id)
                .fetchOptional().map(ProjectRepository::map);
    }

    public long create(long clientId, String name, String status, BigDecimal price, BigDecimal hours,
                       String currency, LocalDate startedAt, LocalDate endedAt) {
        Long id = dsl.resultQuery(
                        "INSERT INTO project (client_id, name, status, price, hours, currency, started_at, ended_at) "
                                + "VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
                        clientId, name, status == null ? "active" : status, price, hours,
                        currency == null ? "IDR" : currency,
                        startedAt == null ? null : java.sql.Date.valueOf(startedAt),
                        endedAt == null ? null : java.sql.Date.valueOf(endedAt))
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat project");
        }
        return id;
    }

    public boolean update(long id, long clientId, String name, String status, BigDecimal price, BigDecimal hours,
                          String currency, LocalDate startedAt, LocalDate endedAt) {
        int rows = dsl.resultQuery(
                        "UPDATE project SET client_id = ?, name = ?, status = ?, price = ?, hours = ?, "
                                + "currency = ?, started_at = ?, ended_at = ? WHERE id = ?",
                        clientId, name, status, price, hours,
                        currency == null ? "IDR" : currency,
                        startedAt == null ? null : java.sql.Date.valueOf(startedAt),
                        endedAt == null ? null : java.sql.Date.valueOf(endedAt), id)
                .execute();
        return rows > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM project WHERE id = ?", id).execute() > 0;
    }

    private static Project map(Record r) {
        return new Project(
                r.get("id", Long.class),
                r.get("client_id", Long.class),
                r.get("client_name", String.class),
                r.get("name", String.class),
                r.get("status", String.class),
                r.get("price", BigDecimal.class),
                r.get("hours", BigDecimal.class),
                r.get("currency", String.class),
                r.get("started_at", LocalDate.class),
                r.get("ended_at", LocalDate.class),
                r.get("created_at", OffsetDateTime.class));
    }
}
