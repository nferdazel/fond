package com.qouver.fond.billing;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import org.junit.jupiter.api.Test;

class InvoicePdfTest {

    private Invoice sample(BigDecimal taxRate) {
        var items = List.of(
                new InvoiceItem(
                        1, "Desain", new BigDecimal("2"), new BigDecimal("150000"), new BigDecimal("300000.00"), 0),
                new InvoiceItem(
                        2, "Revisi", new BigDecimal("1"), new BigDecimal("50000"), new BigDecimal("50000.00"), 1));
        BigDecimal subtotal = InvoiceMath.subtotal(items);
        BigDecimal tax = InvoiceMath.tax(subtotal, taxRate);
        return new Invoice(
                1,
                1,
                "PT Klien",
                null,
                null,
                "INV-2026-0001",
                "sent",
                "IDR",
                BigDecimal.ONE,
                LocalDate.of(2026, 10, 1),
                14,
                taxRate,
                null,
                null,
                subtotal,
                tax,
                InvoiceMath.total(subtotal, tax),
                false,
                items);
    }

    @Test
    void rendersPdfMagicHeader() throws Exception {
        byte[] pdf = InvoicePdf.render(sample(BigDecimal.ZERO), List.of("Penerbit"), "id");
        assertTrue(pdf.length > 100, "PDF harus punya isi");
        assertArrayEquals(new byte[] {'%', 'P', 'D', 'F'}, new byte[] {pdf[0], pdf[1], pdf[2], pdf[3]});
    }

    @Test
    void rendersEnglishToo() {
        byte[] pdf = InvoicePdf.render(sample(new BigDecimal("0.11")), List.of("Issuer"), "en");
        assertTrue(pdf.length > 100);
    }
}
