package com.qouver.fond.monitor;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.PUT;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

import java.util.List;

/**
 * Endpoint monitoring. Dilindungi AuthFilter (kecuali /heartbeat/{token} yang
 * dipanggil skrip server).
 */
@Path("/api/monitors")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class MonitorResource {

    @Inject
    MonitorService service;

    public record MonitorInput(@NotBlank @Size(max = 120) String name,
                               @NotBlank String url,
                               String kind,
                               int intervalSec) {
    }

    public record ActiveInput(boolean active) {
    }

    @GET
    public List<MonitorService.MonitorStatus> statuses() {
        return service.statuses();
    }

    @GET
    @Path("/raw")
    public List<Monitor> raw() {
        return service.list();
    }

    @GET
    @Path("/incidents")
    public List<MonitorRepository.IncidentRow> incidents() {
        return service.incidents(50);
    }

    @POST
    public Response create(@Valid MonitorInput in) {
        var m = service.create(in.name(), in.url(), in.kind(), in.intervalSec());
        return Response.status(Response.Status.CREATED).entity(m).build();
    }

    @PUT
    @Path("/{id}/active")
    public Response setActive(@PathParam("id") long id, ActiveInput in) {
        service.setActive(id, in.active());
        return Response.noContent().build();
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        service.delete(id);
        return Response.noContent().build();
    }

}
