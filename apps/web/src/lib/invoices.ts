import { api } from './api';
import { cache } from './cache';
import type { Invoice, InvoiceInput } from './types';

const INVOICES_KEY = 'invoices:list';

/** Data & mutasi invoice. */
export const invoiceApi = {
  getCached: () => cache.get<Invoice[]>(INVOICES_KEY),
  list: async () => {
    const data = await api<Invoice[]>('/invoices');
    cache.set(INVOICES_KEY, data);
    return data;
  },
  get: (id: number) => api<Invoice>(`/invoices/${id}`),
  create: async (input: InvoiceInput) => {
    const res = await api<Invoice>('/invoices', { method: 'POST', body: input });
    cache.delete(INVOICES_KEY);
    cache.delete('summary');
    return res;
  },
  update: async (id: number, input: InvoiceInput) => {
    const res = await api<Invoice>(`/invoices/${id}`, { method: 'PUT', body: input });
    cache.delete(INVOICES_KEY);
    cache.delete('summary');
    return res;
  },
  updateStatus: async (id: number, status: string) => {
    const res = await api<Invoice>(`/invoices/${id}/status`, {
      method: 'PATCH',
      body: { status }
    });
    cache.delete(INVOICES_KEY);
    cache.delete('summary');
    return res;
  },
  remove: async (id: number) => {
    const res = await api(`/invoices/${id}`, { method: 'DELETE' });
    cache.delete(INVOICES_KEY);
    cache.delete('summary');
    return res;
  },
  /** URL unduh PDF (navigasi langsung, bukan fetch). */
  pdfUrl: (id: number) => `/api/invoices/${id}/pdf`
};
