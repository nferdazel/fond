import { api } from './api';
import { cache } from './cache';

export type MonitorStatus = {
  id: number;
  name: string;
  url: string;
  kind: string;
  active: boolean;
  up: boolean | null;
  statusCode: number | null;
  latencyMs: number | null;
  checkedAt: string | null;
  uptime24h: number;
  pushToken: string | null;
};

export type Incident = {
  id: number;
  monitorId: number;
  monitorName: string;
  startedAt: string;
  resolvedAt: string | null;
  cause: string | null;
};

const MONITORS_KEY = 'monitors:list';
const INCIDENTS_KEY = 'monitors:incidents';

/** Monitoring (pengganti Uptime Kuma). */
export const monitorApi = {
  getCached: () => cache.get<MonitorStatus[]>(MONITORS_KEY),
  getCachedIncidents: () => cache.get<Incident[]>(INCIDENTS_KEY),
  list: async () => {
    const data = await api<MonitorStatus[]>('/monitors');
    cache.set(MONITORS_KEY, data);
    return data;
  },
  incidents: async () => {
    const data = await api<Incident[]>('/monitors/incidents');
    cache.set(INCIDENTS_KEY, data);
    return data;
  },
  create: async (input: { name: string; url: string; kind: string; intervalSec: number }) => {
    const res = await api('/monitors', { method: 'POST', body: input });
    cache.delete(MONITORS_KEY);
    return res;
  },
  setActive: async (id: number, active: boolean) => {
    const res = await api(`/monitors/${id}/active`, { method: 'PUT', body: { active } });
    cache.delete(MONITORS_KEY);
    return res;
  },
  remove: async (id: number) => {
    const res = await api(`/monitors/${id}`, { method: 'DELETE' });
    cache.delete(MONITORS_KEY);
    return res;
  }
};
