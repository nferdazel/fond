package com.qouver.fond.money;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MoneyMathTest {

    @Test
    void convertsWithRate() {
        assertEquals(new BigDecimal("15000000.00"),
                MoneyMath.toIdr(new BigDecimal("1000"), new BigDecimal("15000")));
    }

    @Test
    void nullRateIsOne() {
        assertEquals(new BigDecimal("100.00"), MoneyMath.toIdr(new BigDecimal("100"), null));
    }

    @Test
    void zeroRateFallsBackToOne() {
        assertEquals(new BigDecimal("100.00"), MoneyMath.toIdr(new BigDecimal("100"), BigDecimal.ZERO));
    }

    @Test
    void roundsHalfUp() {
        assertEquals(new BigDecimal("102.35"),
                MoneyMath.toIdr(new BigDecimal("100"), new BigDecimal("1.02345")));
    }
}
