package com.qouver.fond.money;

import java.math.BigDecimal;
import java.math.RoundingMode;

/**
 * Konversi uang. Murni (tanpa DB), agar mudah diuji.
 *
 * Aturan: kurs dibekukan saat transaksi (amount_idr disimpan), bukan dihitung
 * ulang saat laporan. Pembulatan HALF_UP ke 2 desimal.
 */
public final class MoneyMath {

    private MoneyMath() {
    }

    /**
     * amount dalam mata uang asli dikonversi ke IDR memakai kurs saat transaksi.
     * Kurs null atau <= 0 dianggap 1 (untuk mata uang IDR).
     */
    public static BigDecimal toIdr(BigDecimal amount, BigDecimal exchangeRate) {
        BigDecimal rate = (exchangeRate == null || exchangeRate.signum() <= 0)
                ? BigDecimal.ONE
                : exchangeRate;
        return amount.multiply(rate).setScale(2, RoundingMode.HALF_UP);
    }
}
