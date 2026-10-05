package com.qouver.fond.freelance;

import java.time.OffsetDateTime;

/**
 * Klien freelancer.
 */
public record Client(
        long id,
        String name,
        String email,
        String phone,
        String address,
        String taxId,
        String defaultCurrency,
        String notes,
        OffsetDateTime createdAt
) {
}
