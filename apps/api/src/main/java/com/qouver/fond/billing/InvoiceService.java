package com.qouver.fond.billing;

import com.qouver.fond.common.ApiException;
import com.qouver.fond.freelance.ClientRepository;
import com.qouver.fond.freelance.TimeEntryRepository;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Logika bisnis invoice. Satu-satunya lapisan @Transactional modul ini.
 */
@ApplicationScoped
public class InvoiceService {

    private static final Set<String> VALID_STATUS = Set.of("draft", "sent", "paid", "void");

    @Inject
    InvoiceRepository repository;

    @Inject
    ClientRepository clientRepository;

    @Inject
    TimeEntryRepository timeEntryRepository;

    public List<Invoice> list() {
        return repository.findAll();
    }

    public Invoice get(long id) {
        return loadWithTotals(id);
    }

    @Transactional
    public Invoice create(InvoiceInput in) {
        requireClient(in.clientId());
        validate(in);

        String number = generateNumber(in.issuedAt());
        BigDecimal rate = in.exchangeRate() == null ? BigDecimal.ONE : in.exchangeRate();
        String currency = in.currency() == null ? "IDR" : in.currency();
        long id = repository.createHeader(in.clientId(), number, currency, rate,
                in.issuedAt(), in.dueDays(), taxRate(in), in.notes());
        insertItems(id, in.items());
        return loadWithTotals(id);
    }

    @Transactional
    public Invoice update(long id, InvoiceInput in) {
        requireClient(in.clientId());
        validate(in);
        // Status tidak diubah lewat update (lihat updateStatus).
        if (!repository.updateHeader(id, in.clientId(),
                in.currency() == null ? "IDR" : in.currency(),
                in.exchangeRate() == null ? BigDecimal.ONE : in.exchangeRate(),
                in.issuedAt(), in.dueDays(), taxRate(in), in.notes())) {
            throw ApiException.notFound("invoice tidak ditemukan");
        }
        repository.deleteItems(id);
        insertItems(id, in.items());
        return loadWithTotals(id);
    }

    @Transactional
    public Invoice updateStatus(long id, String status) {
        if (status == null || !VALID_STATUS.contains(status)) {
            throw ApiException.badRequest("status tidak valid");
        }
        if (!repository.updateStatus(id, status)) {
            throw ApiException.notFound("invoice tidak ditemukan");
        }
        return loadWithTotals(id);
    }

    @Transactional
    public void delete(long id) {
        // Lepas tautan time entry agar bisa ditagih lagi.
        timeEntryRepository.unlinkFromInvoice(id);
        try {
            if (!repository.delete(id)) {
                throw ApiException.notFound("invoice tidak ditemukan");
            }
        } catch (org.jooq.exception.IntegrityConstraintViolationException e) {
            // FK: invoice masih punya pembayaran. Jangan hapus data finansial diam-diam.
            throw ApiException.conflict("invoice punya pembayaran; hapus pembayarannya dulu");
        }
    }

    // ── internal ──

    /**
     * Buat invoice dari catatan waktu terpilih.
     *
     * Aturan:
     * - Semua time entry harus billable, belum ditagih, dan milik klien ini.
     * - Item dikelompokkan per project: jam (menit/60) x tarif per jam.
     * - Semua project harus bermata uang sama (invoice satu mata uang).
     * - Setelah dibuat, time entry ditautkan ke invoice (cegah double-billing).
     */
    @Transactional
    public Invoice createFromTimeEntries(InvoiceFromTimeEntriesInput in) {
        requireClient(in.clientId());

        // Ambil semua baris siap tagih klien, indeks per id.
        var billable = timeEntryRepository.findBillableByClient(in.clientId());
        Map<Long, TimeEntryRepository.BillableRow> byId = new LinkedHashMap<>();
        for (var row : billable) {
            byId.put(row.timeEntryId(), row);
        }

        // Validasi: setiap id yang diminta harus siap tagih untuk klien ini.
        List<TimeEntryRepository.BillableRow> selected = new ArrayList<>();
        for (Long id : in.timeEntryIds()) {
            var row = byId.get(id);
            if (row == null) {
                throw ApiException.badRequest(
                        "catatan waktu " + id + " tidak valid (bukan milik klien, belum billable, atau sudah ditagih)");
            }
            selected.add(row);
        }

        // Tentukan mata uang: harus seragam.
        String currency = selected.get(0).currency();
        for (var row : selected) {
            if (!currency.equals(row.currency())) {
                throw ApiException.badRequest(
                        "catatan waktu punya mata uang berbeda; pisahkan per mata uang");
            }
        }

        // Kelompokkan menit (dan tarif) per project.
        Map<Long, ProjectAgg> agg = new LinkedHashMap<>();
        for (var row : selected) {
            agg.computeIfAbsent(row.projectId(), k -> new ProjectAgg(row.projectName(), row.hourlyRate()))
                    .minutes += row.minutes();
        }

        // Bangun item: jumlah = jam (2 desimal), harga = tarif per jam.
        List<InvoiceItemInput> items = new ArrayList<>();
        for (var entry : agg.entrySet()) {
            var a = entry.getValue();
            BigDecimal hours = BigDecimal.valueOf(a.minutes)
                    .divide(BigDecimal.valueOf(60), 2, java.math.RoundingMode.HALF_UP);
            BigDecimal rate = a.hourlyRate == null ? BigDecimal.ZERO : a.hourlyRate;
            items.add(new InvoiceItemInput("Tagihan " + a.projectName, hours, rate));
        }

        InvoiceInput input = new InvoiceInput(
                in.clientId(), currency, null, in.issuedAt(),
                in.dueDays() == null ? 14 : in.dueDays(),
                in.taxRate(), in.notes(), items);

        Invoice invoice = create(input);
        timeEntryRepository.linkToInvoice(in.timeEntryIds(), invoice.id());
        return invoice;
    }

    private static final class ProjectAgg {
        final String projectName;
        final BigDecimal hourlyRate;
        int minutes;

        ProjectAgg(String projectName, BigDecimal hourlyRate) {
            this.projectName = projectName;
            this.hourlyRate = hourlyRate;
        }
    }

    private Invoice loadWithTotals(long id) {
        Invoice header = repository.findById(id)
                .orElseThrow(() -> ApiException.notFound("invoice tidak ditemukan"));
        var items = header.items();
        BigDecimal subtotal = InvoiceMath.subtotal(items);
        BigDecimal tax = InvoiceMath.tax(subtotal, header.taxRate());
        BigDecimal total = InvoiceMath.total(subtotal, tax);
        return new Invoice(header.id(), header.clientId(), header.clientName(), header.number(),
                header.status(), header.currency(), header.exchangeRate(), header.issuedAt(),
                header.dueDays(), header.taxRate(), header.notes(), header.createdAt(),
                subtotal, tax, total, items);
    }

    private void insertItems(long invoiceId, List<InvoiceItemInput> items) {
        int order = 0;
        for (var it : items) {
            BigDecimal amount = InvoiceMath.lineAmount(it.quantity(), it.unitPrice());
            repository.createItem(invoiceId, it.description(), it.quantity(),
                    it.unitPrice(), amount, order++);
        }
    }

    private String generateNumber(LocalDate issuedAt) {
        LocalDate date = issuedAt == null ? LocalDate.now() : issuedAt;
        int seq = repository.nextSequence(String.valueOf(date.getYear()));
        return "INV-%d-%04d".formatted(date.getYear(), seq);
    }

    private static BigDecimal taxRate(InvoiceInput in) {
        return in.taxRate() == null ? BigDecimal.ZERO : in.taxRate();
    }

    private void requireClient(Long clientId) {
        if (clientId == null || clientRepository.findById(clientId).isEmpty()) {
            throw ApiException.badRequest("klien tidak ditemukan");
        }
    }

    private void validate(InvoiceInput in) {
        if (in.items() == null || in.items().isEmpty()) {
            throw ApiException.badRequest("invoice harus punya minimal satu item");
        }
        if (in.taxRate() != null && (in.taxRate().signum() < 0 || in.taxRate().compareTo(BigDecimal.ONE) > 0)) {
            throw ApiException.badRequest("tarif pajak tidak wajar");
        }
        for (var it : in.items()) {
            if (it.quantity() == null || it.quantity().signum() <= 0) {
                throw ApiException.badRequest("kuantitas item harus lebih dari 0");
            }
        }
    }
}
