package com.qouver.fond.dashboard;

import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;

/**
 * Angka ringkasan untuk dashboard. Dilindungi AuthFilter.
 */
@Path("/api/summary")
@Produces(MediaType.APPLICATION_JSON)
public class SummaryResource {

    @Inject
    SummaryService service;

    @GET
    public SummaryService.Summary get() {
        return service.get();
    }
}
