package com.qouver.fond.auth;

/**
 * Pengguna aplikasi (proyeksi dari tabel app_user).
 */
public record AuthUser(
        long id,
        String username,
        String displayName,
        String email,
        String role,
        boolean active
) {
    public boolean isOwner() {
        return "owner".equals(role);
    }
}
