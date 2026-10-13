package com.qouver.fond;

import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;

import java.util.Map;

/**
 * Endpoint ping dasar. Verifikasi pipeline build→deploy (Fase 1 hello-world).
 * Health check lengkap ada di /q/health (SmallRye).
 */
@Path("/api/ping")
public class PingResource {

    @GET
    @Produces(MediaType.APPLICATION_JSON)
    public Map<String, String> ping() {
        return Map.of(
                "service", "fond-api",
                "status", "ok"
        );
    }
}
