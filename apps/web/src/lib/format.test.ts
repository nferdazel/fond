import { describe, expect, it } from 'vitest';
import { percent } from './format';

describe('percent', () => {
  it('reports a share with one decimal', () => {
    expect(percent(7.58, 192.39)).toBe('3.9');
    expect(percent(347.07, 347.36)).toBe('99.9');
  });

  it('never reports more than the whole', () => {
    // Minute buckets round up when the window is one hour, which had drawn
    // 140.0% of a 0.1 hour window on the server page.
    expect(percent(0.14, 0.1)).toBe('100.0');
  });

  it('falls back to zero when the whole is missing', () => {
    expect(percent(1, 0)).toBe('0.0');
    expect(percent(Number.NaN, 10)).toBe('0.0');
  });
});
