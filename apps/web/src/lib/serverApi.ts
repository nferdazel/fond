import { api } from './api';
import { cache } from './cache';
import type { ServerStatus } from './types';

export type ServerMetrics = {
  host: ServerStatus['host'];
  services: ServerStatus['services'];
  at: number;
};

const STATUS_KEY = 'server:status';

/** Data status server. */
export const serverApi = {
  getCached: () => cache.get<ServerStatus>(STATUS_KEY),
  status: async () => {
    const data = await api<ServerStatus>('/server/status');
    cache.set(STATUS_KEY, data);
    return data;
  },

  /**
   * Stream metrik via SSE. Mengembalikan fungsi untuk menutup koneksi.
   * EventSource otomatis menyambung ulang bila koneksi putus.
   *
   * Saat error, EventSource tidak mengekspos status HTTP. Kita probe ringan
   * /auth/me (di-throttle): bila balas 401, handler sesi-habis global memicu
   * alih-halaman ke /login, bukan sekadar "Terputus" tanpa alasan.
   */
  openStream(onMetrics: (m: ServerMetrics) => void, onError?: () => void): () => void {
    const es = new EventSource('/api/server/stream', { withCredentials: true });
    es.addEventListener('metrics', (ev) => {
      try {
        onMetrics(JSON.parse((ev as MessageEvent).data));
      } catch {
        // abaikan data rusak
      }
    });
    let lastProbe = 0;
    es.onerror = () => {
      onError?.();
      const now = Date.now();
      if (now - lastProbe > 10_000) {
        lastProbe = now;
        // 401 memicu onUnauthorized (lihat api.ts); error lain diabaikan.
        api('/auth/me').catch(() => {});
      }
    };
    return () => es.close();
  }
};
