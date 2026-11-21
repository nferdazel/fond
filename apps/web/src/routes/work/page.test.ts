import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, waitFor } from '@testing-library/svelte';
import WorkPage from './+page.svelte';

const clients = [{ id: 7, name: 'Qouver', email: null, phone: null, notes: null }];
const projects = [
  {
    id: 3,
    clientId: 7,
    name: 'Fond rebuild',
    price: 0,
    hours: 0,
    currency: 'IDR',
    status: 'active'
  }
];

/**
 * The delete answers 204, then every following read fails: that is the
 * "delete succeeded, reload did not" shape.
 */
function stubFetch() {
  let deleted = false;
  return vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.match(/\/api\/(clients|projects)\/\d+$/) && init?.method === 'DELETE') {
      deleted = true;
      return new Response(null, { status: 204 });
    }
    if (deleted) return new Response(JSON.stringify({ error: 'db down' }), { status: 500 });
    if (url.endsWith('/api/clients')) return new Response(JSON.stringify(clients), { status: 200 });
    if (url.endsWith('/api/projects'))
      return new Response(JSON.stringify(projects), { status: 200 });
    return new Response('{}', { status: 200 });
  });
}

describe('work page delete', () => {
  beforeEach(() => {
    vi.stubGlobal('fetch', stubFetch());
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('drops the deleted project even when the reload fails', async () => {
    const { container } = render(WorkPage);
    await waitFor(() => expect(screen.getByText('Fond rebuild')).toBeInTheDocument());

    const row = screen.getByText('Fond rebuild').closest('tr');
    const remove = row?.querySelector('button.danger') as HTMLButtonElement | null;
    expect(remove).not.toBeNull();
    remove!.click();

    // ConfirmDialog asks first; it is the last "Delete" on screen.
    const confirm = (await screen.findByRole('alertdialog')).querySelectorAll(
      'button'
    )[1] as HTMLButtonElement;
    confirm.click();

    await waitFor(() => expect(screen.queryByText('Fond rebuild')).not.toBeInTheDocument());
    expect(container.textContent).not.toContain('Fond rebuild');
  });
});
