package com.qouver.fond.auth;

import io.quarkus.logging.Log;
import jakarta.inject.Inject;
import jakarta.validation.constraints.NotBlank;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.CookieParam;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.NewCookie;
import jakarta.ws.rs.core.Response;

import java.time.Duration;
import java.util.Map;

/**
 * Endpoint autentikasi. Cookie sesi HttpOnly + SameSite=Strict.
 */
@Path("/api/auth")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class AuthResource {

    static final String COOKIE_NAME = "fond_session";
    private static final Duration COOKIE_TTL = Duration.ofDays(14);

    @Inject
    AuthService authService;

    @Inject
    SessionCookieConfig cookieConfig;

    public record LoginRequest(@NotBlank String username, @NotBlank String password) {
    }

    public record BootstrapRequest(@NotBlank String username, @NotBlank String displayName,
                                   String email, @NotBlank String password) {
    }

    @POST
    @Path("/login")
    public Response login(LoginRequest req) {
        var result = authService.login(req.username(), req.password());
        if (result.isEmpty()) {
            return Response.status(Response.Status.UNAUTHORIZED)
                    .entity(Map.of("error", "kredensial salah"))
                    .build();
        }
        var lr = result.get();
        return Response.ok(Map.of(
                        "username", lr.user().username(),
                        "displayName", lr.user().displayName(),
                        "role", lr.user().role()))
                .cookie(buildSessionCookie(lr.token(), COOKIE_TTL))
                .build();
    }

    @POST
    @Path("/logout")
    public Response logout(@CookieParam(COOKIE_NAME) String token) {
        authService.logout(token);
        return Response.ok(Map.of("ok", true))
                .cookie(buildSessionCookie("", Duration.ZERO))
                .build();
    }

    @GET
    @Path("/me")
    public Response me(@CookieParam(COOKIE_NAME) String token) {
        return authService.authenticate(token)
                .map(u -> Response.ok(Map.of(
                        "username", u.username(),
                        "displayName", u.displayName(),
                        "role", u.role())).build())
                .orElseGet(() -> Response.status(Response.Status.UNAUTHORIZED).build());
    }

    /** Status bootstrap: apakah owner pertama sudah ada. */
    @GET
    @Path("/bootstrap")
    public Response bootstrapStatus() {
        return Response.ok(Map.of("needed", authService.needsBootstrap())).build();
    }

    /** Buat owner pertama. Hanya berlaku bila belum ada user. */
    @POST
    @Path("/bootstrap")
    public Response bootstrap(BootstrapRequest req) {
        var created = authService.bootstrapOwner(
                req.username(), req.displayName(), req.email(), req.password());
        if (created.isEmpty()) {
            return Response.status(Response.Status.CONFLICT)
                    .entity(Map.of("error", "bootstrap sudah dilakukan"))
                    .build();
        }
        Log.infof("Bootstrap owner dibuat: %s", created.get().username());
        return Response.ok(Map.of("username", created.get().username(), "role", "owner")).build();
    }

    private NewCookie buildSessionCookie(String value, Duration ttl) {
        return new NewCookie.Builder(COOKIE_NAME)
                .value(value)
                .path("/")
                .httpOnly(true)
                .secure(cookieConfig.secure())
                .sameSite(NewCookie.SameSite.STRICT)
                .maxAge((int) ttl.toSeconds())
                .build();
    }
}
