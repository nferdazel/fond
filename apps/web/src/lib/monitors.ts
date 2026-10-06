import { api } from './api';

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

/** Monitoring (pengganti Uptime Kuma). */
export const monitorApi = {
  list: () => api<MonitorStatus[]>('/monitors'),
  incidents: () => api<Incident[]>('/monitors/incidents'),
  create: (input: { name: string; url: string; kind: string; intervalSec: number }) =>
    api('/monitors', { method: 'POST', body: input }),
  setActive: (id: number, active: boolean) =>
    api(`/monitors/${id}/active`, { method: 'PUT', body: { active } }),
  remove: (id: number) => api(`/monitors/${id}`, { method: 'DELETE' })
};
