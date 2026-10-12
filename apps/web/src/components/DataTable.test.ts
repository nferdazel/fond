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
        caption: 'Daftar klien',
        head: row('<tr><th>Nama</th></tr>'),
        body: row('<tr><td>Acme</td></tr>')
      }
    });

    const table = screen.getByRole('table', { name: 'Daftar klien' });
    expect(table).toBeInTheDocument();
  });

  it('adds scope="col" to every header cell', () => {
    const { container } = render(DataTable, {
      props: {
        head: row('<tr><th>Nama</th><th>Status</th></tr>'),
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
        emptyText: 'Belum ada klien',
        head: row(''),
        body: row('')
      }
    });

    expect(screen.getByText('Belum ada klien')).toBeInTheDocument();
    expect(screen.queryByRole('table')).toBeNull();
  });
});
