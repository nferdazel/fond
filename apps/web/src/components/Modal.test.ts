import { fireEvent, render } from '@testing-library/svelte';
import { describe, expect, it, vi } from 'vitest';
import Modal from './Modal.svelte';

describe('Modal escape', () => {
  it('runs the latest onClose after the parent replaces it', async () => {
    const first = vi.fn();
    const second = vi.fn();
    // An empty snippet: this test is about which handler runs, not the content.
    const children = (() => undefined) as unknown as Parameters<typeof render>[1];

    const { rerender } = render(Modal, { props: { open: true, onClose: first, children } });

    // A fresh prop value must reach the trap; the first one is stale.
    await rerender({ open: true, onClose: second, children });

    await fireEvent.keyDown(window, { key: 'Escape' });

    expect(first).not.toHaveBeenCalled();
    expect(second).toHaveBeenCalledOnce();
  });
});
