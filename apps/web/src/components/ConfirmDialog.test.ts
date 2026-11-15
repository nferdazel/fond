import { fireEvent, render, screen } from '@testing-library/svelte';
import { describe, expect, it, vi } from 'vitest';
import ConfirmDialog from './ConfirmDialog.svelte';

describe('ConfirmDialog', () => {
  it('does not render when closed', () => {
    render(ConfirmDialog, {
      props: { open: false, onConfirm: vi.fn(), onCancel: vi.fn() }
    });

    expect(screen.queryByRole('alertdialog')).toBeNull();
  });

  it('renders title/message and calls onConfirm when confirmed', async () => {
    const onConfirm = vi.fn();
    render(ConfirmDialog, {
      props: {
        open: true,
        title: 'Delete client',
        message: 'Yakin ingin menghapus?',
        confirmLabel: 'Hapus',
        onConfirm,
        onCancel: vi.fn()
      }
    });

    expect(screen.getByRole('alertdialog', { name: 'Delete client' })).toBeInTheDocument();
    expect(screen.getByText('Yakin ingin menghapus?')).toBeInTheDocument();

    await fireEvent.click(screen.getByRole('button', { name: 'Hapus' }));
    expect(onConfirm).toHaveBeenCalledOnce();
  });

  it('calls onCancel when the cancel button is clicked', async () => {
    const onCancel = vi.fn();
    render(ConfirmDialog, {
      props: { open: true, message: 'Yakin?', onConfirm: vi.fn(), onCancel }
    });

    await fireEvent.click(screen.getByRole('button', { name: 'Cancel' }));
    expect(onCancel).toHaveBeenCalledOnce();
  });

  it('calls onCancel when Escape is pressed', async () => {
    const onCancel = vi.fn();
    render(ConfirmDialog, {
      props: { open: true, message: 'Yakin?', onConfirm: vi.fn(), onCancel }
    });

    await fireEvent.keyDown(window, { key: 'Escape' });
    expect(onCancel).toHaveBeenCalledOnce();
  });
});
