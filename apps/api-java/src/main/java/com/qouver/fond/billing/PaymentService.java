package com.qouver.fond.billing;

import com.qouver.fond.common.ApiException;
import com.qouver.fond.money.MoneyMath;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import java.math.BigDecimal;
import java.util.List;

/**
 * Logika bisnis pembayaran. Menghitung amount_idr (kurs dibekukan) dan
 * menyinkronkan status invoice (lunas bila total bayar >= total tagihan).
 */
@ApplicationScoped
public class PaymentService {

    @Inject
    PaymentRepository repository;

    @Inject
    InvoiceRepository invoiceRepository;

    public List<Payment> list() {
        return repository.findAll();
    }

    public List<Payment> byInvoice(long invoiceId) {
        return repository.findByInvoice(invoiceId);
    }

    @Transactional
    public Payment create(PaymentInput in) {
        if (in.invoiceId() != null) {
            requireInvoice(in.invoiceId());
        }
        String currency = in.currency() == null ? "IDR" : in.currency();
        BigDecimal rate = resolveRate(currency, in.exchangeRate());
        BigDecimal amountIdr = MoneyMath.toIdr(in.amount(), rate);

        long id = repository.create(
                in.invoiceId(), in.paidAt(), in.amount(), currency, rate, amountIdr, in.method(), in.note());
        settleIfPaid(in.invoiceId());
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("pembayaran tidak ditemukan"));
    }

    @Transactional
    public Payment update(long id, PaymentInput in) {
        var existing = repository.findById(id).orElseThrow(() -> ApiException.notFound("pembayaran tidak ditemukan"));
        if (in.invoiceId() != null) {
            requireInvoice(in.invoiceId());
        }
        String currency = in.currency() == null ? "IDR" : in.currency();
        BigDecimal rate = resolveRate(currency, in.exchangeRate());
        BigDecimal amountIdr = MoneyMath.toIdr(in.amount(), rate);

        repository.update(
                id, in.invoiceId(), in.paidAt(), in.amount(), currency, rate, amountIdr, in.method(), in.note());
        // Sinkronkan kedua invoice (lama & baru) bila berubah.
        settleIfPaid(existing.invoiceId());
        if (in.invoiceId() != null && !in.invoiceId().equals(existing.invoiceId())) {
            settleIfPaid(in.invoiceId());
        }
        return repository.findById(id).orElseThrow(() -> ApiException.notFound("pembayaran tidak ditemukan"));
    }

    @Transactional
    public void delete(long id) {
        var existing = repository.findById(id).orElseThrow(() -> ApiException.notFound("pembayaran tidak ditemukan"));
        repository.delete(id);
        settleIfPaid(existing.invoiceId());
    }

    // ── internal ──

    /**
     * Bila total pembayaran sudah menutup total tagihan, tandai invoice `paid`.
     * Bila kurang, kembalikan ke `sent` (dari `paid`).
     */
    private void settleIfPaid(Long invoiceId) {
        if (invoiceId == null) {
            return;
        }
        var invOpt = invoiceRepository.findById(invoiceId);
        if (invOpt.isEmpty()) {
            return;
        }
        var inv = invOpt.get();
        if ("void".equals(inv.status())) {
            return;
        }
        BigDecimal subtotal = InvoiceMath.subtotal(inv.items());
        BigDecimal total = InvoiceMath.total(subtotal, InvoiceMath.tax(subtotal, inv.taxRate()));
        // Bandingkan pada basis IDR: total bayar (amount_idr, kurs dibekukan saat
        // pembayaran) vs total invoice dikonversi memakai kurs invoice yang juga
        // dibekukan saat terbit. Dengan begitu pembayaran beda mata uang tetap benar.
        BigDecimal totalIdr = MoneyMath.toIdr(total, inv.exchangeRate());
        BigDecimal paidIdr = repository.totalPaidIdrForInvoice(invoiceId);

        boolean fullyPaid = paidIdr.compareTo(totalIdr) >= 0;
        if (fullyPaid) {
            if ("draft".equals(inv.status())) {
                // Draft yang sudah dibayar penuh dianggap terbit lebih dulu, agar
                // bila pembayaran dibatalkan nanti status kembalinya konsisten (sent).
                invoiceRepository.updateStatus(invoiceId, "sent");
            }
            if (!"paid".equals(inv.status())) {
                invoiceRepository.updateStatus(invoiceId, "paid");
            }
        } else if ("paid".equals(inv.status())) {
            invoiceRepository.updateStatus(invoiceId, "sent");
        }
    }

    private void requireInvoice(Long invoiceId) {
        if (invoiceRepository.findById(invoiceId).isEmpty()) {
            throw ApiException.badRequest("invoice tidak ditemukan");
        }
    }

    /**
     * Kurs efektif pembayaran. IDR tidak butuh kurs; mata uang lain wajib punya
     * kurs > 0 — tanpa itu amount_idr salah dan ikut menentukan settlement.
     */
    private static BigDecimal resolveRate(String currency, BigDecimal exchangeRate) {
        if (exchangeRate != null && exchangeRate.signum() > 0) {
            return exchangeRate;
        }
        if ("IDR".equals(currency)) {
            return BigDecimal.ONE;
        }
        throw ApiException.badRequest("kurs wajib diisi untuk pembayaran selain IDR");
    }
}
