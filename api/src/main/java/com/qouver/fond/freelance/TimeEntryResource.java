package com.qouver.fond.freelance;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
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

import java.time.LocalDate;
import java.util.List;

/**
 * CRUD time entry. Dilindungi AuthFilter.
 */
@Path("/api/time-entries")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class TimeEntryResource {

    @Inject
    TimeEntryRepository repository;

    @Inject
    ProjectRepository projectRepository;

    public record TimeEntryInput(
            @NotNull Long projectId,
            @NotNull LocalDate workDate,
            @Positive int minutes,
            @Size(max = 500) String description,
            Boolean billable) {
    }

    @GET
    public List<TimeEntry> list(@QueryParam("projectId") Long projectId) {
        return repository.findAll(projectId);
    }

    @GET
    @Path("/{id}")
    public Response get(@PathParam("id") long id) {
        return repository.findById(id)
                .map(t -> Response.ok(t).build())
                .orElseGet(() -> Response.status(Response.Status.NOT_FOUND).build());
    }

    @POST
    public Response create(@Valid TimeEntryInput in) {
        if (projectRepository.findById(in.projectId()).isEmpty()) {
            return badRequest("project tidak ditemukan");
        }
        boolean billable = in.billable() == null || in.billable();
        long id = repository.create(in.projectId(), in.workDate(), in.minutes(),
                in.description(), billable);
        return repository.findById(id)
                .map(t -> Response.status(Response.Status.CREATED).entity(t).build())
                .orElseGet(() -> Response.serverError().build());
    }

    @PUT
    @Path("/{id}")
    public Response update(@PathParam("id") long id, @Valid TimeEntryInput in) {
        if (projectRepository.findById(in.projectId()).isEmpty()) {
            return badRequest("project tidak ditemukan");
        }
        boolean billable = in.billable() == null || in.billable();
        if (!repository.update(id, in.projectId(), in.workDate(), in.minutes(),
                in.description(), billable)) {
            return Response.status(Response.Status.NOT_FOUND).build();
        }
        return repository.findById(id)
                .map(t -> Response.ok(t).build())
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

    private static Response badRequest(String msg) {
        return Response.status(Response.Status.BAD_REQUEST)
                .entity("{\"error\":\"" + msg + "\"}")
                .type(MediaType.APPLICATION_JSON)
                .build();
    }
}
