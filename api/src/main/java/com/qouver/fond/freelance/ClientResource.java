package com.qouver.fond.freelance;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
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
import java.util.Map;

/**
 * CRUD klien. Dilindungi AuthFilter (butuh login).
 */
@Path("/api/clients")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class ClientResource {

    @Inject
    ClientRepository repository;

    /** Data masukan klien. */
    public record ClientInput(
            @NotBlank @Size(max = 200) String name,
            @Email String email,
            String phone,
            String address,
            String taxId,
            @Size(min = 3, max = 3) String defaultCurrency,
            String notes) {
    }

    @GET
    public List<Client> list() {
        return repository.findAll();
    }

    @GET
    @Path("/{id}")
    public Response get(@PathParam("id") long id) {
        return repository.findById(id)
                .map(c -> Response.ok(c).build())
                .orElseGet(() -> Response.status(Response.Status.NOT_FOUND).build());
    }

    @POST
    public Response create(@Valid ClientInput in) {
        long id = repository.create(in.name(), in.email(), in.phone(), in.address(),
                in.taxId(), in.defaultCurrency(), in.notes());
        return repository.findById(id)
                .map(c -> Response.status(Response.Status.CREATED).entity(c).build())
                .orElseGet(() -> Response.serverError().build());
    }

    @PUT
    @Path("/{id}")
    public Response update(@PathParam("id") long id, @Valid ClientInput in) {
        boolean ok = repository.update(id, in.name(), in.email(), in.phone(), in.address(),
                in.taxId(), in.defaultCurrency(), in.notes());
        if (!ok) {
            return Response.status(Response.Status.NOT_FOUND).build();
        }
        return repository.findById(id)
                .map(c -> Response.ok(c).build())
                .orElseGet(() -> Response.serverError().build());
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        if (!repository.delete(id)) {
            return Response.status(Response.Status.NOT_FOUND).build();
        }
        return Response.noContent().build();
    }
}
