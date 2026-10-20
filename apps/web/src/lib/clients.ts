import { api } from './api';
import { cache } from './cache';
import type { Client, ClientInput } from './types';

const CLIENTS_KEY = 'clients:list';

/** Data & mutasi klien. */
export const clientApi = {
  getCached: () => cache.get<Client[]>(CLIENTS_KEY),
  list: async () => {
    const data = await api<Client[]>('/clients');
    cache.set(CLIENTS_KEY, data);
    return data;
  },
  get: (id: number) => api<Client>(`/clients/${id}`),
  create: async (input: ClientInput) => {
    const res = await api<Client>('/clients', { method: 'POST', body: input });
    cache.delete(CLIENTS_KEY);
    cache.delete('summary');
    return res;
  },
  update: async (id: number, input: ClientInput) => {
    const res = await api<Client>(`/clients/${id}`, { method: 'PUT', body: input });
    cache.delete(CLIENTS_KEY);
    cache.delete('summary');
    return res;
  },
  remove: async (id: number) => {
    const res = await api(`/clients/${id}`, { method: 'DELETE' });
    cache.delete(CLIENTS_KEY);
    cache.delete('summary');
    return res;
  }
};
