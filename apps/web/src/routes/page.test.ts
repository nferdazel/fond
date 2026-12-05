import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import OverviewPage from './+page.svelte';
import { cache } from '$lib/cache';

const summary = {
  clients: 6,
  projects: 7,
  invoicesDraft: 1,
  invoicesSent: 1,
  invoicesPaid: 2,
  incomeIdr: 60_750_500,
  activeProjects: [
    {
      id: 6,
      name: 'Fleet dashboard phase 2',
      clientName: 'PT Sinar Jaya Logistik',
      status: 'active'
    }
  ],
  openInvoices: [
    {
      id: 5,
      number: 'INV-2026-0005',
      clientName: 'PT Sinar Jaya Logistik',
      status: 'sent',
      total: 29_000_000,
      currency: 'IDR',
      subtotal: 29_000_000,
      taxAmount: 3_190_000,
      totalWithTax: 32_190_000,
      paid: 0,
      remaining: 32_190_000,
      issuedAt: '2026-11-05',
      dueAt: '2026-11-26',
      lateDays: 8,
      overdue: true,
      exchangeRate: 1
    },
    {
      id: 2,
      number: 'INV-2026-0002',
      clientName: 'Harness Beta LLC',
      status: 'sent',
      total: 500,
      currency: 'USD',
      subtotal: 500,
      taxAmount: 0,
      totalWithTax: 500,
      paid: 100,
      remaining: 400,
      issuedAt: '2026-10-02',
      dueAt: '2026-11-01',
      lateDays: 33,
      overdue: true,
      exchangeRate: 16_000
    }
  ],
  outstanding: [
    { currency: 'IDR', totalWithTax: 52_727_220, paid: 8_000_500, remaining: 44_726_720, count: 3 },
    { currency: 'USD', totalWithTax: 500, paid: 100, remaining: 400, count: 1 }
  ],
  checks: {
    monitors: 13,
    up: 8,
    lastRunAt: '2026-12-03T10:39:27Z',
    observedHours: 7.58,
    windowHours: 192.39
  }
};

const monitors = [
  {
    id: 1,
    name: 'Telegram relay',
    url: '',
    kind: 'http',
    active: true,
    up: null,
    statusCode: null,
    latencyMs: null,
    checkedAt: '2026-12-03T10:39:27Z',
    uptime24h: -1,
    pushToken: null
  },
  {
    id: 7,
    name: 'KRAN Web',
    url: '',
    kind: 'http',
    active: true,
    up: true,
    statusCode: 200,
    latencyMs: 247,
    checkedAt: '2026-12-03T10:39:27Z',
    uptime24h: 99.9,
    pushToken: null
  }
];

function stubFetch({ monitorsFails = false } = {}) {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/summary')) return new Response(JSON.stringify(summary), { status: 200 });
    if (url.endsWith('/api/monitors/incidents')) return new Response('[]', { status: 200 });
    if (url.endsWith('/api/monitors')) {
      if (monitorsFails) return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
      return new Response(JSON.stringify(monitors), { status: 200 });
    }
    if (url.endsWith('/api/projects')) {
      return new Response(
        JSON.stringify([
          {
            id: 6,
            clientId: 1,
            clientName: 'PT Sinar Jaya Logistik',
            name: 'Fleet dashboard phase 2',
            status: 'active',
            price: 42_000_000,
            hours: 96,
            currency: 'IDR',
            startedAt: '2026-11-02',
            endedAt: null,
            createdAt: '2026-11-02'
          }
        ]),
        { status: 200 }
      );
    }
    return new Response('{}', { status: 200 });
  });
}

describe('overview page', () => {
  beforeEach(() => {
    cache.clear();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('puts each currency on its own ledger with its own stated scale', async () => {
    vi.stubGlobal('fetch', stubFetch());
    const { container } = render(OverviewPage);

    await waitFor(() => expect(screen.getByText('PT Sinar Jaya Logistik')).toBeInTheDocument());

    const scales = [...container.querySelectorAll('.scale')].map((el) => el.textContent);
    expect(scales).toHaveLength(2);
    expect(scales[0]).toMatch(/Rupiah/);
    expect(scales[1]).toMatch(/US dollars/);
    // The bar is the remaining amount, so the largest one fills its own scale.
    const fills = [...container.querySelectorAll<HTMLElement>('.fill')];
    expect(parseFloat(fills[0].style.width)).toBe(100);
    // And no exchange rate is applied anywhere on the page.
    expect(container.textContent).not.toMatch(/16[,.]000/);
  });

  it('states the coverage as a sentence and draws no history strip', async () => {
    vi.stubGlobal('fetch', stubFetch());
    const { container } = render(OverviewPage);

    await waitFor(() => expect(screen.getByText('PT Sinar Jaya Logistik')).toBeInTheDocument());
    expect(screen.getByText('3.9% of 192.4 hours')).toBeInTheDocument();
    // 3.9% of the window is not a visualisation input.
    expect(container.querySelector('svg')).toBeNull();
  });

  it('keeps the money when the check register fails', async () => {
    vi.stubGlobal('fetch', stubFetch({ monitorsFails: true }));
    const { container } = render(OverviewPage);

    await waitFor(() => expect(screen.getByText('PT Sinar Jaya Logistik')).toBeInTheDocument());
    expect(screen.getByText(/check list could not be loaded/)).toBeInTheDocument();
    // A failed call is never printed as "0 of 0 checks".
    expect(container.textContent).not.toMatch(/0 of 0/);
  });

  it('names a failed summary and offers the retry instead of zeros', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(JSON.stringify({ error: 'boom' }), { status: 500 }))
    );
    render(OverviewPage);

    await waitFor(() =>
      expect(screen.getByText('The summary could not be loaded.')).toBeInTheDocument()
    );
    expect(screen.getByText('Retry')).toBeInTheDocument();
  });
});
