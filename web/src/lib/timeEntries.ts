import { api } from './api';
import type { BillableRow, TimeEntry, TimeEntryInput } from './types';

/** Data & mutasi catatan waktu. */
export const timeEntryApi = {
  list: (projectId?: number) =>
    api<TimeEntry[]>(projectId ? `/time-entries?projectId=${projectId}` : '/time-entries'),
  billableByClient: (clientId: number) =>
    api<BillableRow[]>(`/time-entries/billable?clientId=${clientId}`),
  get: (id: number) => api<TimeEntry>(`/time-entries/${id}`),
  create: (input: TimeEntryInput) =>
    api<TimeEntry>('/time-entries', { method: 'POST', body: input }),
  update: (id: number, input: TimeEntryInput) =>
    api<TimeEntry>(`/time-entries/${id}`, { method: 'PUT', body: input }),
  remove: (id: number) => api(`/time-entries/${id}`, { method: 'DELETE' })
};
