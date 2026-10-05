package com.qouver.fond.billing;

import java.math.BigDecimal;

/**
 * Satu baris invoice. amount = quantity * unitPrice.
 */
public record InvoiceItem(
        long id,
        String description,
        BigDecimal quantity,
        BigDecimal unitPrice,
        BigDecimal amount,
        int sortOrder
) {
}
