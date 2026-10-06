package com.qouver.fond.auth;

import jakarta.annotation.Priority;
import jakarta.inject.Inject;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.ext.Provider;

import java.util.Set;

/**
 * Filter keamanan API: semua rute `/api/*` harus punya sesi sah,
 * KECUALI rute publik (auth & ping) dan OPTIONS (preflight).
 *
 * Menyimpan {@link AuthUser} ke properti request agar resource bisa memakainya.
 */
@Provider
@Priority(Priorities.AUTHENTICATION)
public class AuthFilter implements ContainerRequestFilter {

    /** Properti request tempat user terautentikasi disimpan. */
    public static final String USER_PROPERTY = "fond.auth.user";

    /** Rute publik, relatif terhadap root aplikasi (termasuk prefix "api/"). */
    private static final Set<String> PUBLIC_PATHS = Set.of(
            "api/auth/login",
            "api/auth/logout",
            "api/auth/me",
            "api/auth/bootstrap",
            "api/ping");

    @Inject
    AuthService authService;

    @Override
    public void filter(ContainerRequestContext ctx) {
        String raw = ctx.getUriInfo().getPath();
        String path = raw.startsWith("/") ? raw.substring(1) : raw;
        String method = ctx.getMethod();

        // Hanya jaga rute /api/*.
        if (!path.startsWith("api/")) {
            return;
        }
        // Heartbeat push monitor (skrip server, tanpa sesi; dilindungi token).
        if (path.startsWith("api/monitor-heartbeat/")) {
            return;
        }
        if ("OPTIONS".equalsIgnoreCase(method) || isPublic(path)) {
            return;
        }

        var cookie = ctx.getCookies().get(AuthResource.COOKIE_NAME);
        String token = cookie != null ? cookie.getValue() : null;

        var user = authService.authenticate(token);
        if (user.isEmpty()) {
            ctx.abortWith(Response.status(Response.Status.UNAUTHORIZED)
                    .entity("{\"error\":\"harus login\"}")
                    .type("application/json")
                    .build());
            return;
        }
        ctx.setProperty(USER_PROPERTY, user.get());
    }

    private boolean isPublic(String path) {
        String normalized = path.startsWith("/") ? path.substring(1) : path;
        return PUBLIC_PATHS.contains(normalized);
    }
}
