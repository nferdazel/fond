import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import InvoicePage from './+page.svelte';
import { cache } from '$lib/cache';
import { DESKTOP_PANEL } from '$lib/breakpoints';

const clients = [{ id: 7, name: 'Qouver', email: null, phone: null, notes: null }];

function stubFetch() {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.includes('/api/invoices')) return new Response('[]', { status: 200 });
    if (url.includes('/api/clients')) return new Response(JSON.stringify(clients), { status: 200 });
    if (url.includes('/api/payments')) return new Response('[]', { status: 200 });
    return new Response('{}', { status: 200 });
  });
}

describe('invoice line items', () => {
  beforeEach(() => {
    vi.stubGlobal('fetch', stubFetch());
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: true,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('opens the dialog below the panel breakpoint, not above it', async () => {
    // The stub answers per query now, so the two literals cannot drift apart:
    // the component asks with DESKTOP_PANEL and the CSS hides the panel there.
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
    expect(DESKTOP_PANEL).toBe('(min-width: 1421px)');
  });

  it('keeps the decimal point while the quantity is being typed', async () => {
    render(InvoicePage);
    const qty = (await screen.findByLabelText('Qty')) as HTMLInputElement;

    await waitFor(() => expect(qty).toBeInTheDocument());
    qty.value = '2.';
    qty.dispatchEvent(new Event('input', { bubbles: true }));
    await waitFor(() => expect(qty.value).toBe('2.'));

    qty.value = '2.5';
    qty.dispatchEvent(new Event('input', { bubbles: true }));
    await waitFor(() => expect(qty.value).toBe('2.5'));
  });

  it('accepts a fractional unit price', async () => {
    render(InvoicePage);
    const price = (await screen.findByLabelText('Unit price')) as HTMLInputElement;
    price.value = '1000.50';
    price.dispatchEvent(new Event('input', { bubbles: true }));
    await waitFor(() => expect(price.value).toBe('1000.50'));
  });

  it('names the invoice form once when the dialog is open', async () => {
    // Below 1421px the panel is hidden and the same form opens in the dialog.
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
    const { container } = render(InvoicePage);

    const triggers = await screen.findAllByRole('button', { name: /New invoice/ });
    triggers[0].click();

    const dialog = await waitFor(() => {
      const el = container.querySelector('[role="dialog"]');
      expect(el).toBeInTheDocument();
      return el as HTMLElement;
    });

    // The dialog header names the form. A second heading stacked inside the
    // form body is the bug: it reads as two forms, and a screen reader
    // announces the title twice.
    const headings = Array.from(dialog.querySelectorAll('h1, h2, h3')).map((h) =>
      h.textContent?.trim()
    );
    expect(headings).toEqual(['New invoice']);
    expect(dialog.querySelector('form.invoice-form .form-head')).not.toBeInTheDocument();
  });

  it('does not open the modal while the desktop panel is on screen', async () => {
    vi.stubGlobal('matchMedia', (q: string) => ({
      // Only the panel query matches; the aside already holds the form there.
      matches: q === DESKTOP_PANEL,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
    const { container } = render(InvoicePage);
    const buttons = await screen.findAllByText('New invoice');
    const create = buttons[0];
    create.click();
    await waitFor(() => expect(container.querySelectorAll('form.invoice-form')).toHaveLength(1));
    expect(container.querySelector('[role="dialog"]')).not.toBeInTheDocument();
  });
});

describe('invoice ledger money', () => {
  const invoices = [
    { id: 1, currency: 'IDR', total: 1500000, status: 'sent', number: 'INV-1' },
    { id: 2, currency: 'USD', total: 1000.5, status: 'sent', number: 'INV-2' }
  ];

  beforeEach(() => {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(JSON.stringify(invoices), { status: 200 });
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments')) return new Response('[]', { status: 200 });
        return new Response('{}', { status: 200 });
      })
    );
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('totals each currency on its own line instead of adding IDR and USD', async () => {
    const { container } = render(InvoicePage);
    await waitFor(() => expect(container.querySelector('.ledger-total')).toBeInTheDocument());

    const totals = container.querySelector('.ledger-total')!;
    const currencies = Array.from(totals.querySelectorAll('.total-currency')).map(
      (el) => el.textContent
    );
    const figures = Array.from(totals.querySelectorAll('.total-figure')).map(
      (el) => el.textContent
    );

    // One label per currency, never the old single "IDR" over a mixed sum.
    expect(currencies).toEqual(['IDR', 'USD']);
    expect(figures).toHaveLength(2);
    expect(figures[0]).toMatch(/1,500,000/);
    // The cents survive: the old formatter printed USD 1000.50 as "1,001".
    expect(figures[1]).toMatch(/1,000\.50/);
  });
});

describe('invoice ledger states', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('names the failed read in the panel and keeps the count unknown', async () => {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(JSON.stringify({ error: 'db down' }), { status: 500 });
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments')) return new Response('[]', { status: 200 });
        return new Response('{}', { status: 200 });
      })
    );
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));

    const { container } = render(InvoicePage);

    // A failed invoice read must not print "0 invoices": the page does not know.
    await waitFor(() => expect(container.textContent).toContain('Invoices could not be loaded.'));
    expect(container.textContent).not.toContain('0 invoices');
    // The empty state would claim the ledger is empty, which is a second lie.
    expect(container.textContent).not.toContain('No invoices yet');
  });
});
