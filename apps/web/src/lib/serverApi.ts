import { api } from './api';
import { cache } from './cache';
import type { ServerStatus } from './types';

export type ServerMetrics = {
  host: ServerStatus['host'];
  services: ServerStatus['services'];
  at: number;
};

const STATUS_KEY = 'server:status';

/** Reconnect backoff for a stream the browser gave up on. */
const RECONNECT_BASE_MS = 2000;
const RECONNECT_MAX_MS = 30_000;

/** `live` = a metric arrived; `reconnecting` = waiting for the next attempt. */
export type StreamState = 'live' | 'reconnecting' | 'stopped';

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
   *
   * EventSource menyambung ulang sendiri hanya bila koneksinya putus di level
   * jaringan. Jawaban non-200 (502 saat deploy, 401 dari filter auth) menutup
   * stream untuk selamanya, jadi yang tertutup kita buat ulang dengan backoff.
   *
   * Saat error, EventSource tidak mengekspos status HTTP. Kita probe ringan
   * /auth/me (di-throttle): bila balas 401, handler sesi-habis global memicu
   * alih-halaman ke /login, bukan sekadar "Terputus" tanpa alasan.
   */
  openStream(
    onMetrics: (m: ServerMetrics) => void,
    onState?: (state: StreamState) => void
  ): () => void {
    let es: EventSource | null = null;
    let retryMs = RECONNECT_BASE_MS;
    let closedByCaller = false;
    let retryTimer: ReturnType<typeof setTimeout> | null = null;
    let lastProbe = 0;

    const connect = () => {
      if (closedByCaller) return;
      const source = new EventSource('/api/server/stream', { withCredentials: true });
      es = source;
      source.addEventListener('metrics', (ev) => {
        retryMs = RECONNECT_BASE_MS;
        onState?.('live');
        try {
          onMetrics(JSON.parse((ev as MessageEvent).data));
        } catch {
          // abaikan data rusak
        }
      });
      source.onerror = () => {
        const now = Date.now();
        if (now - lastProbe > 10_000) {
          lastProbe = now;
          // 401 memicu onUnauthorized (lihat api.ts); error lain diabaikan.
          api('/auth/me').catch(() => {});
        }
        if (source.readyState !== EventSource.CLOSED) {
          // The browser is already retrying this connection.
          onState?.('reconnecting');
          return;
        }
        source.close();
        if (es === source) es = null;
        if (closedByCaller) return;
        onState?.('reconnecting');
        retryTimer = setTimeout(() => {
          retryTimer = null;
          connect();
        }, retryMs);
        retryMs = Math.min(retryMs * 2, RECONNECT_MAX_MS);
      };
    };

    connect();
    return () => {
      closedByCaller = true;
      onState?.('stopped');
      if (retryTimer !== null) clearTimeout(retryTimer);
      es?.close();
      es = null;
    };
  }
};
