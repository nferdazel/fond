import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import ServerPage from './+page.svelte';
import { cache } from '$lib/cache';

const monitor = (over: Record<string, unknown> = {}) => ({
  id: 1,
  name: 'KRAN Web',
  url: 'https://cbs.qouver.com',
  kind: 'http',
  active: true,
  up: true,
  statusCode: 200,
  latencyMs: 247,
  checkedAt: '2026-12-03T10:39:27Z',
  uptime24h: 99.9,
  pushToken: null,
  ...over
});

function stubFetch(monitors: unknown[]) {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/server/status')) return new Response('{}', { status: 500 });
    if (url.endsWith('/api/monitors/incidents')) return new Response('[]', { status: 200 });
    if (url.endsWith('/api/monitors')) {
      return new Response(JSON.stringify(monitors), { status: 200 });
    }
    return new Response('{}', { status: 200 });
  });
}

/**
 * The register is a list, not a table of tabs: one row per target, the state as
 * a word in a fixed right slot, and a bar on one stated scale.
 */
describe('server register', () => {
  beforeEach(() => {
    cache.clear();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('is a list of rows, not a tablist', async () => {
    vi.stubGlobal('fetch', stubFetch([monitor()]));
    const { container } = render(ServerPage);

    await waitFor(() => expect(screen.getByText('KRAN Web')).toBeInTheDocument());
    expect(screen.queryByRole('tablist')).not.toBeInTheDocument();
    expect(screen.queryByRole('tab')).not.toBeInTheDocument();
    expect(container.querySelectorAll('ol > li.lat')).toHaveLength(1);
  });

  it('states the scale in the panel head and keeps every bar inside it', async () => {
    vi.stubGlobal(
      'fetch',
      stubFetch([
        monitor({ id: 1, name: 'KRAN Web', latencyMs: 247 }),
        monitor({ id: 2, name: 'Qouver Web', latencyMs: 151 })
      ])
    );
    const { container } = render(ServerPage);

    await waitFor(() => expect(screen.getByText('KRAN Web')).toBeInTheDocument());
    // The scale is written, not implied: 0 to at least 260 ms, the design's floor.
    expect(screen.getByText(/scale 0 to 260 ms/)).toBeInTheDocument();

    const bars = [...container.querySelectorAll<HTMLElement>('.bar')];
    expect(bars).toHaveLength(2);
    for (const bar of bars) {
      const width = parseFloat(bar.style.width);
      expect(width).toBeGreaterThan(0);
      expect(width).toBeLessThanOrEqual(100);
    }
    // 247 of 260 is the longer bar.
    expect(parseFloat(bars[0].style.width)).toBeGreaterThan(parseFloat(bars[1].style.width));
  });

  it('puts an open incident row first and carries its state as a word', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async (input: RequestInfo | URL) => {
        const url = String(input);
        if (url.endsWith('/api/server/status')) return new Response('{}', { status: 500 });
        if (url.endsWith('/api/monitors/incidents')) {
          return new Response(
            JSON.stringify([
              {
                id: 1,
                monitorId: 19,
                monitorName: 'Telegram relay',
                startedAt: '2026-11-25T10:18:02Z',
                resolvedAt: null,
                cause: 'Connection refused'
              }
            ]),
            { status: 200 }
          );
        }
        if (url.endsWith('/api/monitors')) {
          return new Response(
            JSON.stringify([
              monitor({ id: 1, name: 'KRAN Web', latencyMs: 247 }),
              monitor({
                id: 19,
                name: 'Telegram relay',
                up: false,
                statusCode: null,
                latencyMs: null
              })
            ]),
            { status: 200 }
          );
        }
        return new Response('{}', { status: 200 });
      })
    );
    const { container } = render(ServerPage);

    await waitFor(() => expect(screen.getAllByText('Telegram relay').length).toBeGreaterThan(1));
    const firstRow = container.querySelector('ol > li.lat');
    expect(firstRow?.classList.contains('is-open')).toBe(true);
    expect(firstRow?.textContent).toContain('unmeasured');
  });
});
