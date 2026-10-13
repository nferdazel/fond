package com.qouver.fond.auth;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.time.Duration;
import java.time.Instant;
import java.util.Optional;

/**
 * Logika autentikasi: login, logout, verifikasi sesi, bootstrap owner pertama.
 */
@ApplicationScoped
public class AuthService {

    /** Umur sesi. 14 hari cukup untuk aplikasi internal. */
    private static final Duration SESSION_TTL = Duration.ofDays(14);

    /**
     * Hash bcrypt valid untuk verifikasi dummy saat username tidak ditemukan,
     * agar waktu respons login mirip (anti user-enumeration). Bukan rahasia.
     */
    private static final String DUMMY_HASH = PasswordHasher.hash("dummy-timing-only");

    @Inject
    AuthRepository repository;

    /** Hasil login: token mentah (untuk cookie) bila berhasil. */
    public record LoginResult(String token, AuthUser user) {}

    /**
     * Verifikasi kredensial. Mengembalikan token bila berhasil.
     * Selalu lakukan hash-verify walau user tidak ada, untuk mencegah timing leak.
     */
    @Transactional
    public Optional<LoginResult> login(String username, String password) {
        var rec = repository.findPasswordByUsername(username);
        if (rec.isEmpty()) {
            // Verifikasi terhadap hash dummy agar waktu respons mirip
            // (mencegah user enumeration). Hash dibuat sekali, valid.
            PasswordHasher.verify(password, DUMMY_HASH);
            return Optional.empty();
        }
        var p = rec.get();
        if (!p.active() || !PasswordHasher.verify(password, p.passwordHash())) {
            return Optional.empty();
        }
        var user = repository.findById(p.id()).orElse(null);
        if (user == null) {
            return Optional.empty();
        }
        String token = SessionTokens.generate();
        repository.createSession(
                user.id(), SessionTokens.hash(token), Instant.now().plus(SESSION_TTL));
        return Optional.of(new LoginResult(token, user));
    }

    /** Cari user dari token mentah (cookie). */
    @Transactional
    public Optional<AuthUser> authenticate(String rawToken) {
        if (rawToken == null || rawToken.isBlank()) {
            return Optional.empty();
        }
        String hash = SessionTokens.hash(rawToken);
        var user = repository.findUserBySession(hash);
        user.ifPresent(u -> repository.touchSession(hash));
        return user;
    }

    @Transactional
    public void logout(String rawToken) {
        if (rawToken != null && !rawToken.isBlank()) {
            repository.deleteSession(SessionTokens.hash(rawToken));
        }
    }

    /** True bila belum ada user sama sekali (bootstrap belum dilakukan). */
    public boolean needsBootstrap() {
        return repository.countUsers() == 0;
    }

    /**
     * Buat owner pertama. Gagal (kosong) bila sudah ada user.
     */
    @Transactional
    public Optional<AuthUser> bootstrapOwner(String username, String displayName, String email, String password) {
        // Fast-path: hindari biaya bcrypt untuk request bootstrap setelah owner ada.
        if (repository.countUsers() > 0) {
            return Optional.empty();
        }
        return repository
                .createOwnerIfNone(username, displayName, email, PasswordHasher.hash(password), "owner")
                .flatMap(repository::findById);
    }
}
