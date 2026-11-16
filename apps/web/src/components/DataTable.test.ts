import { createRawSnippet } from 'svelte';
import { render, screen } from '@testing-library/svelte';
import { describe, expect, it } from 'vitest';
import DataTable from './DataTable.svelte';

/** Snippet mentah untuk baris tabel (head/body). */
const row = (html: string) => createRawSnippet(() => ({ render: () => html }));

describe('DataTable', () => {
  it('exposes the caption as the table accessible name', () => {
    render(DataTable, {
      props: {
        caption: 'Client list',
        head: row('<tr><th>Name</th></tr>'),
        body: row('<tr><td>Acme</td></tr>')
      }
    });

    const table = screen.getByRole('table', { name: 'Client list' });
    expect(table).toBeInTheDocument();
  });

  it('adds scope="col" to every header cell', () => {
    const { container } = render(DataTable, {
      props: {
        head: row('<tr><th>Name</th><th>Status</th></tr>'),
        body: row('<tr><td>Acme</td><td>Aktif</td></tr>')
      }
    });

    const headers = container.querySelectorAll('th');
    expect(headers).toHaveLength(2);
    headers.forEach((th) => expect(th).toHaveAttribute('scope', 'col'));
  });

  it('shows the empty state instead of the table', () => {
    render(DataTable, {
      props: {
        empty: true,
        emptyText: 'No clients yet',
        head: row(''),
        body: row('')
      }
    });

    expect(screen.getByText('No clients yet')).toBeInTheDocument();
    expect(screen.queryByRole('table')).toBeNull();
  });

  it('renders the hint and the action inside the empty state', () => {
    render(DataTable, {
      props: {
        empty: true,
        emptyText: 'No clients yet',
        emptyHint: 'Clients you bill appear here.',
        emptyAction: createRawSnippet(() => ({
          render: () => '<button type="button">Add client</button>'
        })),
        head: row(''),
        body: row('')
      }
    });

    expect(screen.getByText('No clients yet')).toBeInTheDocument();
    expect(screen.getByText('Clients you bill appear here.')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Add client' })).toBeInTheDocument();
  });
});
