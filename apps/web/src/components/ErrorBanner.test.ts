import { render, screen } from '@testing-library/svelte';
import { describe, expect, it } from 'vitest';
import ErrorBanner from './ErrorBanner.svelte';

describe('ErrorBanner', () => {
  it('renders the message as an alert', () => {
    render(ErrorBanner, { props: { message: 'nama wajib' } });
    expect(screen.getByRole('alert')).toHaveTextContent('nama wajib');
  });

  it('renders nothing when the message is empty', () => {
    const { container } = render(ErrorBanner, { props: { message: '' } });
    expect(container.querySelector('[role="alert"]')).toBeNull();
  });
});
