import { describe, it, expect, beforeEach } from 'vitest';
import { i18n, en } from './i18n.svelte';

// Note: the file uses runes; Vitest compiles it through the Svelte plugin.
describe('i18n', () => {
  beforeEach(() => {
    i18n.init();
  });

  it('translates a known key in English', () => {
    expect(i18n.t('work.title')).toBe('Work');
  });

  it('substitutes params', () => {
    expect(i18n.t('server.servicesUp', { up: 3, total: 5 })).toBe('3 of 5 services up');
  });

  it('renders an unknown key as itself', () => {
    expect(i18n.t('tidak.ada.kunci')).toBe('tidak.ada.kunci');
  });

  it('ships no Indonesian catalog', () => {
    const values = Object.values(en).join('\n');
    expect(values).not.toMatch(/\b(Ringkasan|Klien|Tagihan|Kerja|Halaman|Proyek)\b/);
  });

  it('formats numbers and dates as en-US', () => {
    expect(i18n.intlLocale()).toBe('en-US');
  });
});
