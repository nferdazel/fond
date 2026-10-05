package com.qouver.fond.auth;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import org.jooq.DSLContext;
import org.jooq.Record;
import org.jooq.impl.DSL;

import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.Optional;

/**
 * Akses data auth via jOOQ (tanpa codegen: tabel/kolom ditulis literal).
 *
 * Tabel: app_user, user_session (lihat V2__user_auth.sql).
 */
@ApplicationScoped
public class AuthRepository {

    private static final org.jooq.Table<Record> APP_USER = DSL.table("app_user");
    private static final org.jooq.Table<Record> USER_SESSION = DSL.table("user_session");

    @Inject
    DSLContext dsl;

    // ── app_user ──

    public Optional<PasswordRecord> findPasswordByUsername(String username) {
        return dsl.select(
                        DSL.field("id", Long.class),
                        DSL.field("password_hash", String.class),
                        DSL.field("role", String.class),
                        DSL.field("active", Boolean.class))
                .from(APP_USER)
                .where(DSL.field("username", String.class).eq(username))
                .fetchOptional()
                .map(r -> new PasswordRecord(
                        r.get(0, Long.class), r.get(1, String.class),
                        r.get(2, String.class), Boolean.TRUE.equals(r.get(3, Boolean.class))));
    }

    public Optional<AuthUser> findByUsername(String username) {
        return dsl.select(
                        DSL.field("id", Long.class),
                        DSL.field("username", String.class),
                        DSL.field("display_name", String.class),
                        DSL.field("email", String.class),
                        DSL.field("role", String.class),
                        DSL.field("active", Boolean.class))
                .from(APP_USER)
                .where(DSL.field("username", String.class).eq(username))
                .fetchOptional()
                .map(AuthRepository::toAuthUser);
    }

    public Optional<AuthUser> findById(long id) {
        return dsl.select(
                        DSL.field("id", Long.class),
                        DSL.field("username", String.class),
                        DSL.field("display_name", String.class),
                        DSL.field("email", String.class),
                        DSL.field("role", String.class),
                        DSL.field("active", Boolean.class))
                .from(APP_USER)
                .where(DSL.field("id", Long.class).eq(id))
                .fetchOptional()
                .map(AuthRepository::toAuthUser);
    }

    public long countUsers() {
        return dsl.selectCount().from(APP_USER).fetchOne(0, Long.class);
    }

    public long createUser(String username, String displayName, String email,
                           String passwordHash, String role) {
        return dsl.insertInto(APP_USER)
                .columns(DSL.field("username"), DSL.field("display_name"),
                        DSL.field("email"), DSL.field("password_hash"), DSL.field("role"))
                .values(DSL.val(username), DSL.val(displayName),
                        DSL.val(email), DSL.val(passwordHash), DSL.val(role))
                .returningResult(DSL.field("id", Long.class))
                .fetchOne(0, Long.class);
    }

    // ── user_session ──

    public void createSession(long userId, String tokenHash, Instant expiresAt) {
        dsl.insertInto(USER_SESSION)
                .columns(DSL.field("user_id"), DSL.field("token_hash"), DSL.field("expires_at"))
                .values(DSL.val(userId), DSL.val(tokenHash),
                        DSL.val(OffsetDateTime.ofInstant(expiresAt, java.time.ZoneOffset.UTC)))
                .execute();
    }

    /** Cari user dari token sesi yang masih berlaku. */
    public Optional<AuthUser> findUserBySession(String tokenHash) {
        var u = DSL.table("app_user").as("u");
        var s = DSL.table("user_session").as("s");
        var uId = u.field("id", Long.class);
        var sUserId = s.field("user_id", Long.class);
        return dsl.select(
                        u.field("id", Long.class),
                        u.field("username", String.class),
                        u.field("display_name", String.class),
                        u.field("email", String.class),
                        u.field("role", String.class),
                        u.field("active", Boolean.class))
                .from(u)
                .join(s).on(sUserId.eq(uId))
                .where(s.field("token_hash", String.class).eq(tokenHash))
                .and(s.field("expires_at", OffsetDateTime.class)
                        .greaterThan(OffsetDateTime.now(java.time.ZoneOffset.UTC)))
                .fetchOptional()
                .map(AuthRepository::toAuthUser);
    }

    public void touchSession(String tokenHash) {
        dsl.update(USER_SESSION)
                .set(DSL.field("last_seen_at"),
                        OffsetDateTime.now(java.time.ZoneOffset.UTC))
                .where(DSL.field("token_hash", String.class).eq(tokenHash))
                .execute();
    }

    public void deleteSession(String tokenHash) {
        dsl.deleteFrom(USER_SESSION)
                .where(DSL.field("token_hash", String.class).eq(tokenHash))
                .execute();
    }

    public int deleteExpiredSessions() {
        return dsl.deleteFrom(USER_SESSION)
                .where(DSL.field("expires_at", OffsetDateTime.class)
                        .lessThan(OffsetDateTime.now(java.time.ZoneOffset.UTC)))
                .execute();
    }

    // ── helpers ──

    private static AuthUser toAuthUser(Record r) {
        return new AuthUser(
                r.get(0, Long.class), r.get(1, String.class), r.get(2, String.class),
                r.get(3, String.class), r.get(4, String.class),
                Boolean.TRUE.equals(r.get(5, Boolean.class)));
    }

    /** Proyeksi khusus login (hash + role + active). */
    public record PasswordRecord(long id, String passwordHash, String role, boolean active) {
    }
}
