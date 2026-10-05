import { api } from './api';
import type { Client, ClientInput } from './types';

/** Data & mutasi klien. */
export const clientApi = {
  list: () => api<Client[]>('/clients'),
  get: (id: number) => api<Client>(`/clients/${id}`),
  create: (input: ClientInput) => api<Client>('/clients', { method: 'POST', body: input }),
  update: (id: number, input: ClientInput) =>
    api<Client>(`/clients/${id}`, { method: 'PUT', body: input }),
  remove: (id: number) => api(`/clients/${id}`, { method: 'DELETE' })
};
