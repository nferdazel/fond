package com.qouver.fond.billing;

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
 * Endpoint HTTP pengeluaran. Hanya transport; bisnis di {@link ExpenseService}.
 * Dilindungi AuthFilter.
 */
@Path("/api/expenses")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class ExpenseResource {

    @Inject
    ExpenseService service;

    @GET
    public List<Expense> list(@QueryParam("projectId") Long projectId) {
        return service.list(projectId);
    }

    @GET
    @Path("/{id}")
    public Expense get(@PathParam("id") long id) {
        return service.get(id);
    }

    @POST
    public Response create(@Valid ExpenseInput in) {
        return Response.status(Response.Status.CREATED).entity(service.create(in)).build();
    }

    @PUT
    @Path("/{id}")
    public Expense update(@PathParam("id") long id, @Valid ExpenseInput in) {
        return service.update(id, in);
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        service.delete(id);
        return Response.noContent().build();
    }
}
