import { describe, it, expect } from 'vitest';
import { i18n, en } from './i18n.svelte';

// Note: the module uses runes, so Vitest compiles it through Svelte (see vite.config).
describe('i18n', () => {
  it('translates a known key', () => {
    expect(i18n.t('work.title')).toBe('Work');
  });

  it('substitutes params', () => {
    expect(i18n.t('server.servicesUp', { up: 3, total: 5 })).toBe('3 of 5 services up');
  });

  it('falls back to the key itself when unknown', () => {
    expect(i18n.t('no.such.key')).toBe('no.such.key');
  });

  it('formats numbers and dates with the en-US tag', () => {
    expect(i18n.intlLocale()).toBe('en-US');
  });

  it('ships a single catalog with no empty values', () => {
    const empty = Object.entries(en)
      .filter(([, value]) => value.trim() === '')
      .map(([key]) => key);
    expect(empty).toEqual([]);
  });
});
