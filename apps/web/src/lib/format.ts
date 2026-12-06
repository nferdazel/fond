/**
 * Number and date formatting for the frame pages.
 *
 * Money arrives as a JSON number token (D-03) and the currency decides the
 * decimals: IDR has none, USD has two. The ledger prints the currency as its own
 * small mark, so these helpers return digits only where the frame asks for that.
 */

import { i18n } from './i18n.svelte';

/**
 * One formatter per (locale, currency, digits). Building an Intl.NumberFormat
 * costs about 30 µs, and the ledger calls these helpers for every row and every
 * balance line, so a whole page would rebuild the same formatters dozens of
 * times per render. The key includes the locale because the app can change it.
 */
const numberFormats = new Map<string, Intl.NumberFormat>();

function numberFormat(key: string, make: () => Intl.NumberFormat): Intl.NumberFormat {
  const cached = numberFormats.get(key);
  if (cached) return cached;
  const format = make();
  numberFormats.set(key, format);
  return format;
}

/** Decimal places the currency actually uses (2 for USD, 0 for IDR). */
export function currencyDigits(currency: string): number {
  const locale = i18n.intlLocale();
  try {
    return (
      numberFormat(`digits|${locale}|${currency}`, () => {
        return new Intl.NumberFormat(locale, { style: 'currency', currency });
      }).resolvedOptions().maximumFractionDigits ?? 2
    );
  } catch {
    return 2;
  }
}

/** Digits only, in the currency's own decimals: `32,190,000`, `400.00`. */
export function amount(value: number, currency: string): string {
  const digits = currencyDigits(currency);
  const locale = i18n.intlLocale();
  return numberFormat(`amount|${locale}|${currency}|${digits}`, () => {
    return new Intl.NumberFormat(locale, {
      minimumFractionDigits: digits,
      maximumFractionDigits: digits
    });
  }).format(Number.isFinite(value) ? value : 0);
}

/** Amount with its currency mark: `Rp32,190,000`, `$400.00`. */
export function money(value: number, currency: string): string {
  const locale = i18n.intlLocale();
  try {
    return numberFormat(`money|${locale}|${currency}`, () => {
      return new Intl.NumberFormat(locale, { style: 'currency', currency });
    }).format(Number.isFinite(value) ? value : 0);
  } catch {
    return `${currency} ${amount(value, currency)}`;
  }
}

/** ISO date or timestamp; a bare `YYYY-MM-DD` is parsed as a local calendar day. */
function toDate(iso: string): Date | null {
  const date = new Date(iso.length === 10 ? `${iso}T00:00:00` : iso);
  return Number.isNaN(date.getTime()) ? null : date;
}

/** Day number and short month, the ledger's date column: `26` / `Nov`. */
export function dayMonth(iso: string | null): { day: string; month: string } {
  if (!iso) return { day: '—', month: '' };
  const date = toDate(iso);
  if (!date) return { day: '—', month: '' };
  const parts = new Intl.DateTimeFormat(i18n.intlLocale(), {
    day: 'numeric',
    month: 'short'
  }).formatToParts(date);
  return {
    day: parts.find((p) => p.type === 'day')?.value ?? '—',
    month: parts.find((p) => p.type === 'month')?.value ?? ''
  };
}

/** `3 Dec 17:39`; a bare date has no time to show, so it stops at the day. */
export function dateTime(iso: string | null): string {
  if (!iso) return '—';
  const date = toDate(iso);
  if (!date) return '—';
  const withTime = iso.length !== 10;
  return new Intl.DateTimeFormat(i18n.intlLocale(), {
    day: 'numeric',
    month: 'short',
    ...(withTime ? { hour: '2-digit' as const, minute: '2-digit' as const, hour12: false } : {})
  })
    .format(date)
    .replace(',', '');
}

/** `3 December 2026` for the rail foot and the hidden page heading. */
export function longDate(date: Date = new Date()): string {
  return new Intl.DateTimeFormat(i18n.intlLocale(), {
    weekday: 'short',
    day: 'numeric',
    month: 'long',
    year: 'numeric'
  }).format(date);
}

/** One decimal, no sign: `3.9`. */
export function percent(part: number, whole: number): string {
  if (!Number.isFinite(part) || !Number.isFinite(whole) || whole <= 0) return '0.0';
  // Minute buckets can round above the window when the window is short. The
  // share of an observed window cannot exceed the whole window.
  return Math.min(100, (part / whole) * 100).toFixed(1);
}

/** Hours with one decimal: `7.6`, `192.4`. */
export function hours(value: number): string {
  return (Number.isFinite(value) ? value : 0).toFixed(1);
}
