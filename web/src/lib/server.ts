import { api } from './api';
import type { ServerStatus } from './types';

/** Data status server. */
export const serverApi = {
  status: () => api<ServerStatus>('/server/status'),
  logs: (project: string, lines = 100) =>
    api<{ project: string; log: string }>(`/server/logs/${project}?lines=${lines}`)
};
