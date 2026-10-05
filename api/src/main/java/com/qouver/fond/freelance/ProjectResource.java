package com.qouver.fond.freelance;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;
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

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/**
 * CRUD project. Dilindungi AuthFilter (butuh login).
 * Project selalu milik seorang klien (clientId wajib ada).
 */
@Path("/api/projects")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class ProjectResource {

    @Inject
    ProjectRepository repository;

    @Inject
    ClientRepository clientRepository;

    public record ProjectInput(
            @NotNull Long clientId,
            @NotBlank @Size(max = 200) String name,
            String status,
            @PositiveOrZero BigDecimal hourlyRate,
            @Size(min = 3, max = 3) String currency,
            LocalDate startedAt,
            LocalDate endedAt) {
    }

    @GET
    public List<Project> list(@QueryParam("clientId") Long clientId) {
        return clientId == null
                ? repository.findAll()
                : repository.findByClient(clientId);
    }

    @GET
    @Path("/{id}")
    public Response get(@PathParam("id") long id) {
        return repository.findById(id)
                .map(p -> Response.ok(p).build())
                .orElseGet(() -> Response.status(Response.Status.NOT_FOUND).build());
    }

    @POST
    public Response create(@Valid ProjectInput in) {
        if (!clientRepository.exists(in.clientId())) {
            return Response.status(Response.Status.BAD_REQUEST)
                    .entity("{\"error\":\"klien tidak ditemukan\"}")
                    .type(MediaType.APPLICATION_JSON)
                    .build();
        }
        long id = repository.create(in.clientId(), in.name(), in.status(), in.hourlyRate(),
                in.currency(), in.startedAt(), in.endedAt());
        return repository.findById(id)
                .map(p -> Response.status(Response.Status.CREATED).entity(p).build())
                .orElseGet(() -> Response.serverError().build());
    }

    @PUT
    @Path("/{id}")
    public Response update(@PathParam("id") long id, @Valid ProjectInput in) {
        if (!clientRepository.exists(in.clientId())) {
            return Response.status(Response.Status.BAD_REQUEST)
                    .entity("{\"error\":\"klien tidak ditemukan\"}")
                    .type(MediaType.APPLICATION_JSON)
                    .build();
        }
        boolean ok = repository.update(id, in.clientId(), in.name(), in.status(), in.hourlyRate(),
                in.currency(), in.startedAt(), in.endedAt());
        if (!ok) {
            return Response.status(Response.Status.NOT_FOUND).build();
        }
        return repository.findById(id)
                .map(p -> Response.ok(p).build())
                .orElseGet(() -> Response.serverError().build());
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        try {
            if (!repository.delete(id)) {
                return Response.status(Response.Status.NOT_FOUND).build();
            }
            return Response.noContent().build();
        } catch (org.jooq.exception.DataAccessException e) {
            // Kemungkinan FK: project masih direferensikan time_entry.
            return Response.status(Response.Status.CONFLICT)
                    .entity("{\"error\":\"project masih dipakai (mis. time entry)\"}")
                    .type(MediaType.APPLICATION_JSON)
                    .build();
        }
    }
}
