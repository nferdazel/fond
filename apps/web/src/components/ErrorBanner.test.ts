import { render, screen } from '@testing-library/svelte';
import { describe, expect, it } from 'vitest';
import ErrorBanner from './ErrorBanner.svelte';

describe('ErrorBanner', () => {
  it('renders the message as an alert', () => {
    render(ErrorBanner, { props: { message: 'name is required' } });
    expect(screen.getByRole('alert')).toHaveTextContent('name is required');
  });

  it('renders nothing when the message is empty', () => {
    const { container } = render(ErrorBanner, { props: { message: '' } });
    expect(container.querySelector('[role="alert"]')).toBeNull();
  });
});
