import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import ServerPage from './+page.svelte';
import { cache } from '$lib/cache';

const monitor = (over: Record<string, unknown> = {}) => ({
  id: 1,
  name: 'KRAN API',
  url: 'https://cbs.qouver.com/healthz',
  kind: 'http',
  active: true,
  up: true,
  statusCode: 200,
  latencyMs: 222,
  checkedAt: '2026-12-03T10:39:27Z',
  uptime24h: 99.9,
  pushToken: null,
  ...over
});

const summary = (over: Record<string, unknown> = {}) => ({
  clients: 6,
  projects: 7,
  invoicesDraft: 1,
  invoicesSent: 1,
  invoicesPaid: 2,
  incomeIdr: 60_750_500,
  activeProjects: [],
  openInvoices: [],
  outstanding: [
    { currency: 'IDR', totalWithTax: 52_727_220, paid: 8_000_500, remaining: 44_726_720, count: 3 }
  ],
  checks: {
    monitors: 13,
    up: 8,
    lastRunAt: '2026-12-03T10:39:27Z',
    observedHours: 7.58,
    windowHours: 192.39
  },
  ...over
});

/** The register answers; the summary and the incident list are switchable. */
function stubFetch({
  summaryFails = false,
  monitorsFails = false,
  incidentsFails = false,
  monitors = [monitor()]
}: {
  summaryFails?: boolean;
  monitorsFails?: boolean;
  incidentsFails?: boolean;
  monitors?: unknown[];
} = {}) {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/monitors/incidents')) {
      if (incidentsFails) return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
      return new Response('[]', { status: 200 });
    }
    if (url.endsWith('/api/monitors')) {
      if (monitorsFails) return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
      return new Response(JSON.stringify(monitors), { status: 200 });
    }
    if (url.endsWith('/api/summary')) {
      if (summaryFails) return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
      return new Response(JSON.stringify(summary()), { status: 200 });
    }
    return new Response('{}', { status: 200 });
  });
}

describe('server page', () => {
  beforeEach(() => {
    cache.clear();
    vi.stubGlobal('fetch', stubFetch());
    vi.stubGlobal(
      'EventSource',
      class {
        addEventListener() {}
        close() {}
      }
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('keeps the register when the summary fails', async () => {
    vi.stubGlobal('fetch', stubFetch({ summaryFails: true }));
    render(ServerPage);

    // The register is the page: a 500 on the summary must not blank it.
    await waitFor(() => expect(screen.getByText('KRAN API')).toBeInTheDocument());
    expect(screen.getAllByText(/could not be measured/).length).toBeGreaterThan(0);
    expect(screen.queryByText('Loading…')).not.toBeInTheDocument();
  });

  it('names a failed register instead of drawing an empty one', async () => {
    vi.stubGlobal('fetch', stubFetch({ monitorsFails: true }));
    render(ServerPage);

    await waitFor(() =>
      expect(screen.getByText('The check register could not be loaded.')).toBeInTheDocument()
    );
    // A failed read must never be printed as "no monitor is registered".
    expect(screen.queryByText(/No monitor is registered/)).not.toBeInTheDocument();
  });

  it('does not claim an incident when the incident read failed', async () => {
    vi.stubGlobal('fetch', stubFetch({ incidentsFails: true }));
    render(ServerPage);

    await waitFor(() => expect(screen.getByText('KRAN API')).toBeInTheDocument());
    expect(screen.getByText(/incident list could not be loaded/)).toBeInTheDocument();
    expect(screen.queryByText('No incident is open.')).not.toBeInTheDocument();
    // A failed count is not a zero: "0 still open" would be a fact the page cannot know.
    expect(screen.queryByText(/0 still open/)).not.toBeInTheDocument();
  });

  it('draws a bar for a reading and an empty track for a missing one', async () => {
    vi.stubGlobal(
      'fetch',
      stubFetch({
        monitors: [
          monitor({ id: 1, name: 'KRAN API', latencyMs: 222 }),
          monitor({ id: 2, name: 'Fond API (local)', up: null, statusCode: null, latencyMs: null })
        ]
      })
    );
    const { container } = render(ServerPage);

    await waitFor(() => expect(screen.getByText('KRAN API')).toBeInTheDocument());

    // An unmeasured target is an empty track, never a short bar at zero.
    const tracks = container.querySelectorAll('.track');
    expect(tracks).toHaveLength(2);
    const [measured, missing] = [...tracks];
    expect(measured.querySelector('.bar')).not.toBeNull();
    expect(missing.classList.contains('empty')).toBe(true);
    expect(missing.querySelector('.bar')).toBeNull();
    expect(screen.getByText('unmeasured')).toBeInTheDocument();
  });

  it('marks the loading state busy instead of printing bare text', async () => {
    // A request that never settles keeps the page in its loading state.
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise(() => {}))
    );
    render(ServerPage);
    const busy = document.querySelector('[aria-busy="true"]');
    expect(busy).not.toBeNull();
  });
});
