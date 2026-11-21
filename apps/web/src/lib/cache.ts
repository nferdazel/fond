/**
 * Cache memori sederhana untuk data API di sisi klien (SWR pattern).
 *
 * Mengeliminasi kedip loading saat navigasi antar tab/halaman.
 * Data yang sudah pernah diambil akan langsung ditampilkan seketika saat halaman
 * di-mount, sementara pembaruan data berjalan di latar belakang (background refresh).
 */

const store = new Map<string, unknown>();

export const cache = {
  get<T>(key: string): T | undefined {
    return store.get(key) as T | undefined;
  },
  set<T>(key: string, data: T): void {
    store.set(key, data);
  },
  delete(key: string): void {
    store.delete(key);
  },
  /** Drop every key that starts with `prefix` (e.g. one list and its variants). */
  deletePrefix(prefix: string): void {
    for (const key of store.keys()) {
      if (key.startsWith(prefix)) store.delete(key);
    }
  },
  clear(): void {
    store.clear();
  }
};
