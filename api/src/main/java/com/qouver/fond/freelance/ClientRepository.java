package com.qouver.fond.freelance;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;
import org.jooq.Record;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

/**
 * Akses data klien via jOOQ (resultQuery, SQL bertanda-tanya).
 */
@ApplicationScoped
public class ClientRepository {

    @Inject
    DSLContext dsl;

    public List<Client> findAll() {
        return dsl.resultQuery(
                        "SELECT id, name, email, phone, address, tax_id, default_currency, notes, created_at "
                                + "FROM client ORDER BY name")
                .fetch()
                .map(ClientRepository::map);
    }

    public Optional<Client> findById(long id) {
        return dsl.resultQuery(
                        "SELECT id, name, email, phone, address, tax_id, default_currency, notes, created_at "
                                + "FROM client WHERE id = ?", id)
                .fetchOptional()
                .map(ClientRepository::map);
    }

    public long create(String name, String email, String phone, String address,
                       String taxId, String defaultCurrency, String notes) {
        Long id = dsl.resultQuery(
                        "INSERT INTO client (name, email, phone, address, tax_id, default_currency, notes) "
                                + "VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id",
                        name, email, phone, address, taxId,
                        defaultCurrency == null ? "IDR" : defaultCurrency, notes)
                .fetchOne("id", Long.class);
        if (id == null) {
            throw new IllegalStateException("gagal membuat client");
        }
        return id;
    }

    public boolean update(long id, String name, String email, String phone, String address,
                          String taxId, String defaultCurrency, String notes) {
        int rows = dsl.resultQuery(
                        "UPDATE client SET name = ?, email = ?, phone = ?, address = ?, tax_id = ?, "
                                + "default_currency = ?, notes = ?, updated_at = now() WHERE id = ?",
                        name, email, phone, address, taxId,
                        defaultCurrency == null ? "IDR" : defaultCurrency, notes, id)
                .execute();
        return rows > 0;
    }

    public boolean delete(long id) {
        return dsl.resultQuery("DELETE FROM client WHERE id = ?", id).execute() > 0;
    }

    public boolean exists(long id) {
        Integer one = dsl.resultQuery("SELECT 1 FROM client WHERE id = ?", id)
                .fetchOne(0, Integer.class);
        return one != null;
    }

    private static Client map(Record r) {
        return new Client(
                r.get("id", Long.class),
                r.get("name", String.class),
                r.get("email", String.class),
                r.get("phone", String.class),
                r.get("address", String.class),
                r.get("tax_id", String.class),
                r.get("default_currency", String.class),
                r.get("notes", String.class),
                r.get("created_at", OffsetDateTime.class));
    }
}
