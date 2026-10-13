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
 * Endpoint HTTP project. Hanya transport; bisnis ada di {@link ProjectService}.
 * Dilindungi AuthFilter (butuh login).
 */
@Path("/api/projects")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class ProjectResource {

    @Inject
    ProjectService service;

    @GET
    public List<Project> list(@QueryParam("clientId") Long clientId) {
        return service.list(clientId);
    }

    @GET
    @Path("/{id}")
    public Project get(@PathParam("id") long id) {
        return service.get(id);
    }

    @POST
    public Response create(@Valid ProjectInput in) {
        return Response.status(Response.Status.CREATED).entity(service.create(in)).build();
    }

    @PUT
    @Path("/{id}")
    public Project update(@PathParam("id") long id, @Valid ProjectInput in) {
        return service.update(id, in);
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        service.delete(id);
        return Response.noContent().build();
    }
}
