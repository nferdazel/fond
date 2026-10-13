package com.qouver.fond.dashboard;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import java.math.BigDecimal;
import java.util.List;

/**
 * Data untuk Overview (command center): angka ringkasan + daftar yang butuh
 * perhatian (project aktif, invoice belum lunas). Orkestrasi; query ada di
 * {@link SummaryRepository}.
 */
@ApplicationScoped
public class SummaryService {

    @Inject
    SummaryRepository repository;

    public record ProjectRow(long id, String name, String clientName, String status) {}

    public record InvoiceRow(
            long id, String number, String clientName, String status, BigDecimal total, String currency) {}

    public record Summary(
            long clients,
            long projects,
            long invoicesDraft,
            long invoicesSent,
            long invoicesPaid,
            BigDecimal incomeIdr,
            List<ProjectRow> activeProjects,
            List<InvoiceRow> openInvoices) {}

    public Summary get() {
        return new Summary(
                repository.countClients(),
                repository.countProjects(),
                repository.countInvoicesByStatus("draft"),
                repository.countInvoicesByStatus("sent"),
                repository.countInvoicesByStatus("paid"),
                repository.incomeIdr(),
                repository.activeProjects(),
                repository.openInvoices());
    }
}
