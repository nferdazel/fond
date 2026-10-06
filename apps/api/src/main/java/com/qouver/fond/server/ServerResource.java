package com.qouver.fond.server;

import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;

import org.eclipse.microprofile.config.inject.ConfigProperty;

import java.util.List;
import java.util.Map;

/**
 * Endpoint status server (host + health on-demand untuk scene 3D).
 * Riwayat/pengawasan ada di modul monitor. Dilindungi AuthFilter.
 */
@Path("/api/server")
@Produces(MediaType.APPLICATION_JSON)
public class ServerResource {

    @Inject
    ServerService service;

    /** Daftar target health, pola "Nama=https://...". */
    @ConfigProperty(name = "fond.server.services")
    List<String> services;

    @GET
    @Path("/status")
    public Map<String, Object> status() {
        var health = service.checkServices(services);
        var metrics = service.metrics();
        return Map.of(
                "services", health,
                "host", metrics);
    }
}
