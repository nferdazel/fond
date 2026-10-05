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
}
