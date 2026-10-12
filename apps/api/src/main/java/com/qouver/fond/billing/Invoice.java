package com.qouver.fond.billing;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;

/**
 * Invoice. Mata uang asli + kurs dibekukan saat terbit (lihat V1__init.sql).
 * Status: draft | sent | paid | void.
 */
public record Invoice(
        long id,
        long clientId,
        String clientName,
        Long projectId,
        String projectName,
        String number,
        String status,
        String currency,
        BigDecimal exchangeRate,
        LocalDate issuedAt,
        int dueDays,
        BigDecimal taxRate,
        String notes,
        OffsetDateTime createdAt,
        BigDecimal subtotal,
        BigDecimal taxAmount,
        BigDecimal total,
        boolean overdue,
        List<InvoiceItem> items) {}
