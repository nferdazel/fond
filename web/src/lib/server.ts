import { api } from './api';
import type { ServerStatus } from './types';

export type ServerMetrics = {
  host: ServerStatus['host'];
  services: ServerStatus['services'];
  at: number;
};

/** Data status server. */
export const serverApi = {
  status: () => api<ServerStatus>('/server/status'),
  logs: (project: string, lines = 100) =>
    api<{ project: string; log: string }>(`/server/logs/${project}?lines=${lines}`),

  /**
   * Stream metrik via SSE. Mengembalikan fungsi untuk menutup koneksi.
   * EventSource otomatis menyambung ulang bila koneksi putus.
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
    es.onerror = () => onError?.();
    return () => es.close();
  }
};
