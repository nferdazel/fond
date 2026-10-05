package com.qouver.fond.billing;

import jakarta.inject.Inject;
import jakarta.validation.Valid;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.DELETE;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.PATCH;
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
 * Endpoint HTTP invoice. Hanya transport; bisnis di {@link InvoiceService}.
 * Dilindungi AuthFilter.
 */
@Path("/api/invoices")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class InvoiceResource {

    @Inject
    InvoiceService service;

    @Inject
    IssuerConfig issuer;

    /** Ubah status saja. */
    public record StatusInput(String status) {
    }

    @GET
    public List<Invoice> list() {
        return service.list();
    }

    @GET
    @Path("/{id}")
    public Invoice get(@PathParam("id") long id) {
        return service.get(id);
    }

    @GET
    @Path("/{id}/pdf")
    @Produces("application/pdf")
    public Response pdf(@PathParam("id") long id, @QueryParam("lang") String lang) {
        Invoice inv = service.get(id);
        byte[] bytes = InvoicePdf.render(inv, issuer.lines(), lang == null ? "id" : lang);
        String filename = inv.number() + ".pdf";
        return Response.ok(bytes)
                .type("application/pdf")
                .header("Content-Disposition", "inline; filename=\"" + filename + "\"")
                .build();
    }

    @POST
    public Response create(@Valid InvoiceInput in) {
        return Response.status(Response.Status.CREATED).entity(service.create(in)).build();
    }

    @POST
    @Path("/from-time-entries")
    public Response createFromTimeEntries(@Valid InvoiceFromTimeEntriesInput in) {
        return Response.status(Response.Status.CREATED)
                .entity(service.createFromTimeEntries(in))
                .build();
    }

    @PUT
    @Path("/{id}")
    public Invoice update(@PathParam("id") long id, @Valid InvoiceInput in) {
        return service.update(id, in);
    }

    @PATCH
    @Path("/{id}/status")
    public Invoice updateStatus(@PathParam("id") long id, StatusInput in) {
        return service.updateStatus(id, in.status());
    }

    @DELETE
    @Path("/{id}")
    public Response delete(@PathParam("id") long id) {
        service.delete(id);
        return Response.noContent().build();
    }
}
