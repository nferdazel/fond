import { render } from '@testing-library/svelte';
import { describe, expect, it } from 'vitest';
import Sparkline from './Sparkline.svelte';

describe('Sparkline', () => {
  it('draws the scaled line path and a dot for a series', () => {
    const { container } = render(Sparkline, {
      props: { values: [0, 10], width: 160, height: 40 }
    });

    const paths = container.querySelectorAll('path');
    expect(paths).toHaveLength(2);
    // hi = 10: titik pertama y=39, terakhir y=1 (padding 1px + skala 2px).
    expect(paths[1].getAttribute('d')).toBe('M0.0,39.0 L160.0,1.0');
    expect(container.querySelector('circle')).not.toBeNull();
  });

  it('renders no paths when there are fewer than two points', () => {
    const { container } = render(Sparkline, { props: { values: [5] } });
    expect(container.querySelectorAll('path')).toHaveLength(0);
  });
});
