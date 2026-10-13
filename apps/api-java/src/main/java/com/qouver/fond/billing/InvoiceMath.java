package com.qouver.fond.billing;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.List;

/**
 * Perhitungan invoice. Murni (tanpa DB), agar mudah diuji.
 *
 * Aturan uang: selalu BigDecimal; pembulatan HALF_UP ke skala 2 (mata uang).
 */
public final class InvoiceMath {

    private InvoiceMath() {
    }

    /** amount = quantity * unitPrice, dibulatkan ke 2 desimal. */
    public static BigDecimal lineAmount(BigDecimal quantity, BigDecimal unitPrice) {
        return quantity.multiply(unitPrice).setScale(2, RoundingMode.HALF_UP);
    }

    public static BigDecimal subtotal(List<InvoiceItem> items) {
        return items.stream()
                .map(InvoiceItem::amount)
                .reduce(BigDecimal.ZERO, BigDecimal::add)
                .setScale(2, RoundingMode.HALF_UP);
    }

    /** Pajak = subtotal * taxRate (taxRate 0 = non-PKP, hasil 0). */
    public static BigDecimal tax(BigDecimal subtotal, BigDecimal taxRate) {
        if (taxRate == null || taxRate.signum() == 0) {
            return BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP);
        }
        return subtotal.multiply(taxRate).setScale(2, RoundingMode.HALF_UP);
    }

    public static BigDecimal total(BigDecimal subtotal, BigDecimal tax) {
        return subtotal.add(tax).setScale(2, RoundingMode.HALF_UP);
    }
}
