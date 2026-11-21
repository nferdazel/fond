import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import ServerPage from './+page.svelte';

/**
 * A group of toggle buttons, not a tablist: a tablist needs arrow keys, a
 * roving tabindex and a tabpanel to be honest about what it is.
 */
function stubFetch() {
  return vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url.endsWith('/api/server/status')) {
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
    if (url.endsWith('/api/monitors')) return new Response('[]', { status: 200 });
    if (url.endsWith('/api/monitors/incidents')) return new Response('[]', { status: 200 });
    return new Response('{}', { status: 200 });
  });
}

describe('server page filter', () => {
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

  it('is a labelled toggle group, not a tablist', async () => {
    render(ServerPage);
    const group = await screen.findByRole('group', { name: 'Filter monitors by category' });

    expect(screen.queryByRole('tablist')).not.toBeInTheDocument();
    expect(screen.queryByRole('tab')).not.toBeInTheDocument();

    const all = group.querySelector('button')!;
    expect(all).toHaveAttribute('aria-pressed', 'true');

    group.querySelectorAll('button')[1].click();
    await waitFor(() =>
      expect(group.querySelectorAll('button')[1]).toHaveAttribute('aria-pressed', 'true')
    );
    expect(group.querySelectorAll('button')[0]).toHaveAttribute('aria-pressed', 'false');
  });
});
