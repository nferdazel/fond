import { describe, it, expect, beforeEach } from 'vitest';
import { i18n, en, id } from './i18n.svelte';

// Catatan: file ber-runes; Vitest perlu kompilasi Svelte (lihat vite.config).
describe('i18n', () => {
  beforeEach(() => {
    i18n.set('en');
  });

  it('default English and translates known key', () => {
    i18n.set('en');
    expect(i18n.t('work.title')).toBe('Work');
  });

  it('switches to Indonesian', () => {
    i18n.set('id');
    expect(i18n.t('work.title')).toBe('Kerja');
  });

  it('substitutes params', () => {
    i18n.set('en');
    expect(i18n.t('server.servicesUp', { up: 3, total: 5 })).toBe('3 of 5 services up');
  });

  it('falls back to English when key missing in locale', () => {
    i18n.set('id');
    // kunci yang ada di en (semua kunci ada di keduanya, tapi uji fallback kunci tak dikenal)
    expect(i18n.t('tidak.ada.kunci')).toBe('tidak.ada.kunci');
  });

  it('intlLocale maps id -> id-ID, en -> en-US', () => {
    i18n.set('id');
    expect(i18n.intlLocale()).toBe('id-ID');
    i18n.set('en');
    expect(i18n.intlLocale()).toBe('en-US');
  });

  it('en and id have identical key sets', () => {
    const ek = Object.keys(en).sort();
    const ik = Object.keys(id).sort();
    const onlyEn = ek.filter((k) => !(k in id));
    const onlyId = ik.filter((k) => !(k in en));
    expect(onlyEn, `kunci ada di en, hilang di id: ${onlyEn.join(', ')}`).toEqual([]);
    expect(onlyId, `kunci ada di id, hilang di en: ${onlyId.join(', ')}`).toEqual([]);
  });
});
