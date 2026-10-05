package com.qouver.fond.freelance;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.PUT;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

import java.util.List;

/**
 * Endpoint HTTP catatan waktu. Hanya transport.
 * Bisnis ada di {@link TimeEntryService}. Dilindungi AuthFilter.
 */
@Path("/api/time-entries")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class TimeEntryResource {

    @Inject
    TimeEntryService service;

    @GET
    public List<TimeEntry> list(@QueryParam("projectId") Long projectId) {
        return service.list(projectId);
    }

    @GET
    @Path("/billable")
    public List<TimeEntryRepository.BillableRow> billable(@QueryParam("clientId") long clientId) {
        return service.billableByClient(clientId);
    }

    @GET
    @Path("/{id}")
    public TimeEntry get(@PathParam("id") long id) {
        return service.get(id);
    }

    @POST
    public Response create(@Valid TimeEntryInput in) {
        return Response.status(Response.Status.CREATED).entity(service.create(in)).build();
    }

    @PUT
    @Path("/{id}")
    public TimeEntry update(@PathParam("id") long id, @Valid TimeEntryInput in) {
        return service.update(id, in);
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        service.delete(id);
        return Response.noContent().build();
    }
}
