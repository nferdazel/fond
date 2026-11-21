import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import ServerPage from './+page.svelte';

/** Only /server/status fails; monitors and incidents answer 200. */
function stubFetch() {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/server/status')) {
      return new Response(JSON.stringify({ error: 'boom' }), { status: 500 });
    }
    if (url.endsWith('/api/monitors')) {
      return new Response(
        JSON.stringify([
          {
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
            pushToken: null
          }
        ]),
        { status: 200 }
      );
    }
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
});
