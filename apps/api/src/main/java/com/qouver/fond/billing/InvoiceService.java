package com.qouver.fond.billing;

import com.qouver.fond.common.ApiException;
import com.qouver.fond.freelance.ClientRepository;
import com.qouver.fond.freelance.ProjectRepository;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.util.List;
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
    ProjectRepository projectRepository;

    public List<Invoice> list() {
        return repository.findAll();
    }

    public Invoice get(long id) {
        return loadWithTotals(id);
    }

    @Transactional
    public Invoice create(InvoiceInput in) {
        requireClient(in.clientId());
        requireProject(in.projectId());
        validate(in);

        String number = generateNumber(in.issuedAt());
        BigDecimal rate = in.exchangeRate() == null ? BigDecimal.ONE : in.exchangeRate();
        String currency = in.currency() == null ? "IDR" : in.currency();
        long id;
        try {
            id = repository.createHeader(
                    in.clientId(),
                    in.projectId(),
                    number,
                    currency,
                    rate,
                    in.issuedAt(),
                    in.dueDays(),
                    taxRate(in),
                    in.notes());
        } catch (org.jooq.exception.IntegrityConstraintViolationException e) {
            // UNIQUE(number): dua pembuatan bersamaan bisa mengambil nomor yang sama.
            throw ApiException.conflict("nomor invoice bentrok; coba lagi");
        }
        insertItems(id, in.items());
        return loadWithTotals(id);
    }

    @Transactional
    public Invoice update(long id, InvoiceInput in) {
        requireClient(in.clientId());
        requireProject(in.projectId());
        validate(in);
        Invoice current = repository.findById(id).orElseThrow(() -> ApiException.notFound("invoice tidak ditemukan"));
        if ("void".equals(current.status())) {
            // void = final; invoice yang dibatalkan tidak diubah lagi.
            throw ApiException.conflict("invoice sudah dibatalkan (void)");
        }
        // Status tidak diubah lewat update (lihat updateStatus).
        if (!repository.updateHeader(
                id,
                in.clientId(),
                in.projectId(),
                in.currency() == null ? "IDR" : in.currency(),
                in.exchangeRate() == null ? BigDecimal.ONE : in.exchangeRate(),
                in.issuedAt(),
                in.dueDays(),
                taxRate(in),
                in.notes())) {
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
        Invoice current = repository.findById(id).orElseThrow(() -> ApiException.notFound("invoice tidak ditemukan"));
        if ("void".equals(current.status())) {
            // void = final; invoice yang dibatalkan tidak dihidupkan lagi.
            throw ApiException.conflict("invoice sudah dibatalkan (void)");
        }
        if (!repository.updateStatus(id, status)) {
            throw ApiException.notFound("invoice tidak ditemukan");
        }
        return loadWithTotals(id);
    }

    @Transactional
    public void delete(long id) {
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

    private Invoice loadWithTotals(long id) {
        // mapHeader sudah menghitung subtotal/tax/total/overdue (dipakai juga oleh list).
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("invoice tidak ditemukan"));
    }

    private void insertItems(long invoiceId, List<InvoiceItemInput> items) {
        int order = 0;
        for (var it : items) {
            BigDecimal amount = InvoiceMath.lineAmount(it.quantity(), it.unitPrice());
            repository.createItem(invoiceId, it.description(), it.quantity(), it.unitPrice(), amount, order++);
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

    private void requireProject(Long projectId) {
        if (projectId != null && projectRepository.findById(projectId).isEmpty()) {
            throw ApiException.badRequest("project tidak ditemukan");
        }
    }

    private void validate(InvoiceInput in) {
        if (in.items() == null || in.items().isEmpty()) {
            throw ApiException.badRequest("invoice harus punya minimal satu item");
        }
        if (in.taxRate() != null && (in.taxRate().signum() < 0 || in.taxRate().compareTo(BigDecimal.ONE) > 0)) {
            throw ApiException.badRequest("tarif pajak tidak wajar");
        }
        if (in.exchangeRate() != null && !fitsNumeric(in.exchangeRate(), 18, 6)) {
            throw ApiException.badRequest("kurs terlalu besar");
        }
        for (var it : in.items()) {
            if (it.quantity() == null || it.quantity().signum() <= 0) {
                throw ApiException.badRequest("kuantitas item harus lebih dari 0");
            }
            if (it.unitPrice() == null) {
                throw ApiException.badRequest("harga satuan item wajib");
            }
            // Tolak nilai yang tak muat kolom NUMERIC agar tidak jadi error DB 500 saat insert.
            if (!fitsNumeric(it.quantity(), 12, 2)) {
                throw ApiException.badRequest("kuantitas item terlalu besar");
            }
            if (!fitsNumeric(it.unitPrice(), 14, 2)) {
                throw ApiException.badRequest("harga satuan item terlalu besar");
            }
            BigDecimal amount = InvoiceMath.lineAmount(it.quantity(), it.unitPrice());
            if (!fitsNumeric(amount, 14, 2)) {
                throw ApiException.badRequest("total baris item terlalu besar");
            }
        }
    }

    /**
     * true bila value muat kolom NUMERIC(precision, scale). Nilai dibulatkan ke
     * `scale` dulu (seperti perilaku Postgres) lalu dicek: digit integer
     * (precision - scale) tidak boleh melebihi p - s.
     */
    private static boolean fitsNumeric(BigDecimal value, int precision, int scale) {
        if (value == null) {
            return true;
        }
        BigDecimal rounded = value.setScale(scale, RoundingMode.HALF_UP);
        return rounded.precision() - rounded.scale() <= precision - scale;
    }
}
