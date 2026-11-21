import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import InvoicePage from './+page.svelte';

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

  it('does not open the modal while the desktop panel is on screen', async () => {
    vi.stubGlobal('matchMedia', (q: string) => ({
      matches: true, // 1421px and wider: the aside already holds the form
      media: q,
      addEventListener() {},
      removeEventListener() {}
    }));
    const { container } = render(InvoicePage);
    const buttons = await screen.findAllByText('New invoice');
    const create = buttons[0];
    create.click();
    await waitFor(() =>
      expect(container.querySelectorAll('form.invoice-form')).toHaveLength(1)
    );
    expect(container.querySelector('[role="dialog"]')).not.toBeInTheDocument();
  });
});
