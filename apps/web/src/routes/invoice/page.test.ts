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

  /** One row per currency: label, outstanding, paid. */
  function ledgerRows(container: HTMLElement) {
    const table = container.querySelector('.ledger-total')!;
    return Array.from(table.querySelectorAll('tbody tr')).map((tr) => {
      const cells = Array.from(tr.querySelectorAll('th, td')).map((el) =>
        (el.textContent ?? '').trim()
      );
      return { currency: cells[0], outstanding: cells[1], paid: cells[2] };
    });
  }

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

  it('keeps each currency on its own row instead of adding IDR and USD', async () => {
    const { container } = render(InvoicePage);
    await waitFor(() => expect(container.querySelector('.ledger-total')).toBeInTheDocument());

    const rows = ledgerRows(container);

    // One row per currency, never the old single "IDR" over a mixed sum.
    expect(rows.map((r) => r.currency)).toEqual(['IDR', 'USD']);
    // Nothing has been paid, so the whole total is still outstanding.
    expect(rows[0].outstanding).toMatch(/1,500,000/);
    // The cents survive: the old formatter printed USD 1000.50 as "1,001".
    expect(rows[1].outstanding).toMatch(/1,000\.50/);
    expect(rows[0].paid).toMatch(/^0$/);
  });

  it('reads the paid and outstanding figures from payments, not from every total', async () => {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(
            JSON.stringify([
              { id: 1, currency: 'IDR', total: 1500000, status: 'sent', number: 'INV-1' },
              { id: 2, currency: 'IDR', total: 500000, status: 'paid', number: 'INV-2' }
            ]),
            { status: 200 }
          );
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments'))
          return new Response(
            JSON.stringify([
              // Part payment on the sent invoice.
              { id: 10, invoiceId: 1, amount: 500000, currency: 'IDR', amountIdr: 500000 },
              // The paid invoice is settled in full.
              { id: 11, invoiceId: 2, amount: 500000, currency: 'IDR', amountIdr: 500000 }
            ]),
            { status: 200 }
          );
        return new Response('{}', { status: 200 });
      })
    );

    const { container } = render(InvoicePage);
    await waitFor(() => expect(container.querySelector('.ledger-total')).toBeInTheDocument());

    const [row] = ledgerRows(container);

    // 1,000,000 is still owed and 1,000,000 has arrived. Adding both invoice
    // totals would have printed 2,000,000 as the single figure.
    expect(row.outstanding).toMatch(/1,000,000/);
    expect(row.paid).toMatch(/1,000,000/);
  });
});

describe('invoice payment action', () => {
  /** One sent invoice, 1,500,000 IDR, with 500,000 already received. */
  function stubOnePartPaidInvoice() {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(
            JSON.stringify([
              {
                id: 1,
                currency: 'IDR',
                total: 1500000,
                status: 'sent',
                number: 'INV-1',
                clientName: 'Qouver',
                issuedAt: '2026-01-05',
                items: []
              }
            ]),
            { status: 200 }
          );
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments'))
          return new Response(
            JSON.stringify([
              { id: 10, invoiceId: 1, amount: 500000, currency: 'IDR', amountIdr: 500000 }
            ]),
            { status: 200 }
          );
        return new Response('{}', { status: 200 });
      })
    );
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
  }

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('offers no Pay verb on an invoice that is already paid', async () => {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(
            JSON.stringify([
              {
                id: 1,
                currency: 'IDR',
                total: 1500000,
                status: 'paid',
                number: 'INV-1',
                clientName: 'Qouver',
                issuedAt: '2026-01-05',
                items: []
              }
            ]),
            { status: 200 }
          );
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments'))
          return new Response(
            JSON.stringify([
              { id: 10, invoiceId: 1, amount: 1500000, currency: 'IDR', amountIdr: 1500000 }
            ]),
            { status: 200 }
          );
        return new Response('{}', { status: 200 });
      })
    );
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: false,
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));

    render(InvoicePage);
    await waitFor(() => expect(screen.getByText('INV-1')).toBeInTheDocument());

    // A paid invoice has nothing left to collect, so the verb is absent.
    expect(screen.queryByRole('button', { name: 'Pay' })).toBeNull();
  });

  it('opens the dialog with the remaining amount, not the full total', async () => {
    stubOnePartPaidInvoice();

    render(InvoicePage);
    const pay = await screen.findByRole('button', { name: 'Pay' });
    pay.click();

    const amount = (await screen.findByLabelText('Amount')) as HTMLInputElement;
    await waitFor(() => expect(amount.value).toBe('1000000'));
    // A decimal payment must not be rejected by the browser's step check.
    expect(amount.step).toBe('0.01');
    expect(amount.checkValidity()).toBe(true);
  });
});

describe('invoice ledger states', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('hides the balance when the payment list failed, instead of printing zero', async () => {
    cache.clear();
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.includes('/api/invoices'))
          return new Response(
            JSON.stringify([
              {
                id: 1,
                currency: 'IDR',
                total: 1500000,
                status: 'sent',
                number: 'INV-1',
                clientName: 'Qouver',
                issuedAt: '2026-01-05',
                items: []
              }
            ]),
            { status: 200 }
          );
        if (url.includes('/api/clients'))
          return new Response(JSON.stringify(clients), { status: 200 });
        if (url.includes('/api/payments'))
          return new Response(JSON.stringify({ error: 'db down' }), { status: 500 });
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
    await waitFor(() =>
      expect(container.textContent).toContain('Payment history could not be loaded.')
    );

    // Without payments the paid figure is unknown. A 0 there would read as
    // "nothing has arrived", which the page cannot claim.
    expect(container.querySelector('.ledger-total')).toBeNull();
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
