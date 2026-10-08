package com.qouver.fond.billing;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;

class InvoiceMathTest {

    private InvoiceItem item(String desc, String qty, String price) {
        BigDecimal q = new BigDecimal(qty);
        BigDecimal p = new BigDecimal(price);
        return new InvoiceItem(0, desc, q, p, InvoiceMath.lineAmount(q, p), 0);
    }

    @Test
    void lineAmountMultiplies() {
        assertEquals(new BigDecimal("300.00"), InvoiceMath.lineAmount(new BigDecimal("2"), new BigDecimal("150")));
    }

    @Test
    void lineAmountRoundsHalfUp() {
        assertEquals(new BigDecimal("10.01"), InvoiceMath.lineAmount(new BigDecimal("3"), new BigDecimal("3.335")));
    }

    @Test
    void subtotalSumsItems() {
        var items = List.of(item("a", "1", "100"), item("b", "2", "50"));
        assertEquals(new BigDecimal("200.00"), InvoiceMath.subtotal(items));
    }

    @Test
    void taxZeroWhenNoRate() {
        assertEquals(new BigDecimal("0.00"), InvoiceMath.tax(new BigDecimal("200"), BigDecimal.ZERO));
    }

    @Test
    void taxElevenPercent() {
        assertEquals(new BigDecimal("22.00"),
                InvoiceMath.tax(new BigDecimal("200"), new BigDecimal("0.11")));
    }

    @Test
    void totalIsSubtotalPlusTax() {
        assertEquals(new BigDecimal("222.00"),
                InvoiceMath.total(new BigDecimal("200.00"), new BigDecimal("22.00")));
    }

    // ── Kasus nyata: quantity desimal (jam parsial) ──

    @Test
    void fractionalQuantityRoundsHalfUp() {
        // 1.5 jam x 133.333 = 199999.5 -> 199999.50
        assertEquals(new BigDecimal("199999.50"),
                InvoiceMath.lineAmount(new BigDecimal("1.5"), new BigDecimal("133333")));
    }

    @Test
    void fractionalQuantityRoundsUpAtHalfCent() {
        // 2.5 x 3.333 = 8.3325 -> HALF_UP -> 8.33
        assertEquals(new BigDecimal("8.33"),
                InvoiceMath.lineAmount(new BigDecimal("2.5"), new BigDecimal("3.333")));
    }

    @Test
    void fractionalHoursTimesDerivedRate() {
        // Harga project 2.000.000 / 3 jam = 666666.67/jam (dibulatkan).
        // 3 jam x 666666.67 = 2000000.01 (pembulatan terlihat di sini).
        assertEquals(new BigDecimal("2000000.01"),
                InvoiceMath.lineAmount(new BigDecimal("3"), new BigDecimal("666666.67")));
    }

    @Test
    void subtotalOfManyFractionalLines() {
        var items = List.of(
                item("a", "1.5", "100000"),  // 150000.00
                item("b", "0.25", "100000"), // 25000.00
                item("c", "0.1", "33333"));  // 3333.30
        assertEquals(new BigDecimal("178333.30"), InvoiceMath.subtotal(items));
    }

    @Test
    void zeroQuantityGivesZero() {
        assertEquals(new BigDecimal("0.00"),
                InvoiceMath.lineAmount(BigDecimal.ZERO, new BigDecimal("100")));
    }

    @Test
    void largeAmountNoOverflow() {
        // 1e9 x 1e6 harus tetap presisi (BigDecimal, bukan double).
        assertEquals(new BigDecimal("1000000000000000.00"),
                InvoiceMath.lineAmount(new BigDecimal("1000000000"), new BigDecimal("1000000")));
    }
}
