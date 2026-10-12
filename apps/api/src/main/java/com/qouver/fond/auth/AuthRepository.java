package com.qouver.fond.auth;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.time.Instant;
import java.util.Optional;
import org.jooq.DSLContext;

/**
 * Akses data auth via jOOQ.
 *
 * Tanpa codegen, query ditulis sebagai SQL bertanda-tanya (:name) dan
 * dieksekusi lewat DSLContext.resultQuery — menghindari ketergantungan pada
 * API pembentuk query yang rawan salah tanpa skema ter-generate.
 *
 * Tabel: app_user, user_session (lihat V2__user_auth.sql).
 */
@ApplicationScoped
public class AuthRepository {

    private static final String USER_COLUMNS = "u.id, u.username, u.display_name, u.email, u.role, u.active";

    @Inject
    DSLContext dsl;

    // ── app_user ──

    public Optional<PasswordRecord> findPasswordByUsername(String username) {
        var rows = dsl.resultQuery("SELECT id, password_hash, role, active FROM app_user WHERE username = ?", username)
                .fetch();
        if (rows.isEmpty()) {
            return Optional.empty();
        }
        var r = rows.get(0);
        return Optional.of(new PasswordRecord(
                r.get("id", Long.class),
                r.get("password_hash", String.class),
                r.get("role", String.class),
                Boolean.TRUE.equals(r.get("active", Boolean.class))));
    }

    public Optional<AuthUser> findById(long id) {
        var rows = dsl.resultQuery("SELECT " + USER_COLUMNS + " FROM app_user u WHERE u.id = ?", id)
                .fetch();
        return rows.isEmpty() ? Optional.empty() : Optional.of(toAuthUser(rows.get(0)));
    }

    public long countUsers() {
        Long n = dsl.resultQuery("SELECT count(*) AS n FROM app_user").fetchOne("n", Long.class);
        return n == null ? 0 : n;
    }

    /**
     * Insert owner bila belum ada user. Satu statement (bukan cek-lalu-insert),
     * jadi jendela race sangat sempit — tapi belum terkunci penuh pada READ
     * COMMITTED. Untuk single-owner, bootstrap dilakukan sekali secara manual.
     */
    public Optional<Long> createOwnerIfNone(
            String username, String displayName, String email, String passwordHash, String role) {
        Long id = dsl.resultQuery(
                        "INSERT INTO app_user (username, display_name, email, password_hash, role) "
                                + "SELECT ?, ?, ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM app_user) "
                                + "RETURNING id",
                        username,
                        displayName,
                        email,
                        passwordHash,
                        role)
                .fetchOne("id", Long.class);
        return Optional.ofNullable(id);
    }

    // ── user_session ──

    public void createSession(long userId, String tokenHash, Instant expiresAt) {
        // Kirim sebagai Timestamp (java.sql) — OffsetDateTime tidak dipetakan
        // benar oleh driver untuk kolom timestamptz dalam konteks ini.
        dsl.resultQuery(
                        "INSERT INTO user_session (user_id, token_hash, expires_at) VALUES (?, ?, ?)",
                        userId,
                        tokenHash,
                        java.sql.Timestamp.from(expiresAt))
                .execute();
    }

    /** Cari user dari token sesi yang masih berlaku. */
    public Optional<AuthUser> findUserBySession(String tokenHash) {
        var rows = dsl.resultQuery(
                        "SELECT " + USER_COLUMNS + " FROM app_user u "
                                + "JOIN user_session s ON s.user_id = u.id "
                                + "WHERE s.token_hash = ? AND s.expires_at > now()",
                        tokenHash)
                .fetch();
        return rows.isEmpty() ? Optional.empty() : Optional.of(toAuthUser(rows.get(0)));
    }

    public void touchSession(String tokenHash) {
        // Throttle: perbarui hanya bila terakhir > 1 jam lalu, agar tidak ada UPDATE tiap request.
        dsl.resultQuery(
                        "UPDATE user_session SET last_seen_at = now() WHERE token_hash = ? "
                                + "AND (last_seen_at IS NULL OR last_seen_at < now() - interval '1 hour')",
                        tokenHash)
                .execute();
    }

    public void deleteSession(String tokenHash) {
        dsl.resultQuery("DELETE FROM user_session WHERE token_hash = ?", tokenHash)
                .execute();
    }

    /** Hapus semua sesi yang sudah kedaluwarsa; kembalikan jumlah baris terhapus. */
    public int deleteExpiredSessions() {
        return dsl.resultQuery("DELETE FROM user_session WHERE expires_at < now()")
                .execute();
    }

    // ── helpers ──

    private static AuthUser toAuthUser(org.jooq.Record r) {
        return new AuthUser(
                r.get("id", Long.class),
                r.get("username", String.class),
                r.get("display_name", String.class),
                r.get("email", String.class),
                r.get("role", String.class),
                Boolean.TRUE.equals(r.get("active", Boolean.class)));
    }

    /** Proyeksi khusus login (hash + role + active). */
    public record PasswordRecord(long id, String passwordHash, String role, boolean active) {}
}
