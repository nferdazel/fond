import { describe, expect, it, vi } from 'vitest';
import { percent } from './format';

describe('percent', () => {
  it('reports a share with one decimal', () => {
    expect(percent(7.58, 192.39)).toBe('3.9');
    expect(percent(347.07, 347.36)).toBe('99.9');
  });

  it('never reports more than the whole', () => {
    // Minute buckets round up when the window is one hour, which had drawn
    // 140.0% of a 0.1 hour window on the server page.
    expect(percent(0.14, 0.1)).toBe('100.0');
  });

  it('falls back to zero when the whole is missing', () => {
    expect(percent(1, 0)).toBe('0.0');
    expect(percent(Number.NaN, 10)).toBe('0.0');
  });
});

describe('number formatter cache', () => {
  it('builds one formatter per (locale, currency, digits) and reuses it', async () => {
    vi.resetModules();
    const calls: string[] = [];
    const Real = Intl.NumberFormat;
    // A class, not a function: the app calls `new Intl.NumberFormat(...)`.
    class Counting extends Real {
      constructor(locale?: string | string[], opts?: Intl.NumberFormatOptions) {
        super(locale, opts);
        calls.push(`${locale}|${opts?.style ?? 'decimal'}|${opts?.currency ?? ''}`);
      }
    }
    const spy = vi
      .spyOn(Intl, 'NumberFormat')
      .mockImplementation(Counting as unknown as typeof Intl.NumberFormat);

    const { amount, money } = await import('./format');

    // Ask twice for the same shape: the second answer must reuse the first
    // formatter. `currencyDigits` builds its own probe formatter, so the count
    // is two per currency, not one.
    expect(amount(32190000, 'IDR')).toBe('32,190,000');
    expect(amount(2220, 'IDR')).toBe('2,220');
    const afterFirst = calls.length;
    expect(afterFirst).toBeGreaterThan(0);

    expect(amount(500, 'IDR')).toBe('500');
    expect(calls).toHaveLength(afterFirst);

    // A different currency is a different key, so it may add formatters.
    expect(money(400, 'USD')).toContain('400.00');
    const afterUsd = calls.length;
    expect(money(2400, 'USD')).toContain('2,400.00');
    expect(calls).toHaveLength(afterUsd);

    spy.mockRestore();
  });
});
