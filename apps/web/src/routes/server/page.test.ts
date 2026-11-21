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
  latencyMs: 42,
  checkedAt: '2026-11-21T02:00:00Z',
  uptime24h: 99.9,
  pushToken: null,
  ...over
});

/** statusOptional: when false the host read answers 200 with real metrics. */
function stubFetch({ statusFails = true, monitors = [monitor()] } = {}) {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/server/status')) {
      if (statusFails) return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
      return new Response(
        JSON.stringify({
          services: [],
          host: {
            load1: 0.4,
            load5: 0.3,
            load15: 0.2,
            memTotalKb: 8_000_000,
            memAvailableKb: 6_000_000,
            diskTotalBytes: 80_000_000_000,
            diskFreeBytes: 60_000_000_000
          }
        }),
        { status: 200 }
      );
    }
    if (url.endsWith('/api/monitors'))
      return new Response(JSON.stringify(monitors), { status: 200 });
    if (url.endsWith('/api/monitors/incidents')) return new Response('[]', { status: 200 });
    return new Response('{}', { status: 200 });
  });
}

describe('server page', () => {
  beforeEach(() => {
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

  it('names the failed call instead of sitting on Loading…', async () => {
    render(ServerPage);

    await waitFor(() =>
      expect(screen.getByText('Host metrics could not be loaded.')).toBeInTheDocument()
    );
    expect(screen.queryByText('Loading…')).not.toBeInTheDocument();
    // A failed host read must not be reported as an empty page.
    expect(
      screen.getByText('The server status could not be loaded. Try Reload.')
    ).toBeInTheDocument();
  });

  it('stops the clock, the probe and the formatter while the tab is hidden', async () => {
    vi.stubGlobal('fetch', stubFetch({ statusFails: false }));
    render(ServerPage);
    await waitFor(() => expect(screen.getByText(/^load /)).toBeInTheDocument());

    const pingCalls = () =>
      (fetch as unknown as ReturnType<typeof vi.fn>).mock.calls.filter((c) =>
        String(c[0]).endsWith('/api/ping')
      ).length;
    const before = pingCalls();

    Object.defineProperty(document, 'hidden', { value: true, configurable: true });
    document.dispatchEvent(new Event('visibilitychange'));

    vi.useFakeTimers();
    await vi.advanceTimersByTimeAsync(120_000);
    expect(pingCalls()).toBe(before);

    Object.defineProperty(document, 'hidden', { value: false, configurable: true });
    document.dispatchEvent(new Event('visibilitychange'));
    await vi.advanceTimersByTimeAsync(12_000);
    expect(pingCalls()).toBeGreaterThan(before);
    vi.useRealTimers();
  });

  it('does not claim COPIED when the clipboard is refused', async () => {
    vi.stubGlobal(
      'fetch',
      stubFetch({ statusFails: false, monitors: [monitor({ kind: 'push', pushToken: 'abc123' })] })
    );
    Object.defineProperty(navigator, 'clipboard', {
      value: { writeText: vi.fn(async () => Promise.reject(new Error('denied'))) },
      configurable: true
    });

    render(ServerPage);
    const button = await screen.findByText('TOKEN');
    button.click();

    await waitFor(() => expect(screen.getByText('FAILED')).toBeInTheDocument());
    expect(screen.queryByText('COPIED')).not.toBeInTheDocument();
  });

  it('announces the machine state once, not the ticking age', async () => {
    vi.stubGlobal('fetch', stubFetch({ statusFails: false }));
    render(ServerPage);
    await waitFor(() => expect(screen.getByText(/^load /)).toBeInTheDocument());

    // One polite region, and it holds the fact that changed, never staleAge:
    // a live region containing a 1 s clock re-announces for as long as the
    // stream is down and drowns every other message on the page.
    const regions = document.querySelectorAll('[aria-live]');
    expect(regions).toHaveLength(1);
    expect(regions[0]).toHaveAttribute('role', 'status');
    expect(regions[0].textContent).toMatch(/services up/);
    expect(regions[0].textContent).not.toMatch(/\d+s\b/);

    // The visible sentence is not a live region at all.
    const line = document.querySelector('.machine-line');
    expect(line).not.toHaveAttribute('role');
    expect(line).not.toHaveAttribute('aria-live');
  });

  it('marks the loading state busy instead of printing bare text', async () => {
    // An earlier test in this file warmed the cache; the loading branch only
    // renders on a cold boot.
    cache.clear();
    // A request that never settles keeps the page in its loading state.
    vi.stubGlobal(
      'fetch',
      vi.fn(() => new Promise(() => {}))
    );
    render(ServerPage);
    const busy = document.querySelector('[aria-busy="true"]');
    expect(busy).not.toBeNull();
    // A rule that draws once is the only motion here; nothing loops.
    expect(busy!.querySelector('.pulse-bar')).not.toBeNull();
  });
});
