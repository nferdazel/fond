// Setup Vitest: daftarkan matcher jest-dom (sekaligus tipe untuk svelte-check).
import '@testing-library/jest-dom/vitest';

// Node 22+ sudah punya global `localStorage` sendiri, dan nilainya undefined
// tanpa --localstorage-file. jsdom melihat slot itu sudah terisi lalu tidak
// memasang miliknya, jadi `localStorage` undefined walau environment jsdom.
// Sambungkan kembali ke store milik window (jsdom menyimpannya di _localStorage).
const storage = (window as Window & { _localStorage?: Storage })._localStorage;
if (!globalThis.localStorage && storage) {
  Object.defineProperty(window, 'localStorage', { value: storage, configurable: true });
  Object.defineProperty(globalThis, 'localStorage', {
    value: storage,
    configurable: true,
    writable: true
  });
}
