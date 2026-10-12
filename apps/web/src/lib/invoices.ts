import { api } from './api';
import type { Invoice, InvoiceInput } from './types';

/** Data & mutasi invoice. */
export const invoiceApi = {
  list: () => api<Invoice[]>('/invoices'),
  get: (id: number) => api<Invoice>(`/invoices/${id}`),
  create: (input: InvoiceInput) => api<Invoice>('/invoices', { method: 'POST', body: input }),
  update: (id: number, input: InvoiceInput) =>
    api<Invoice>(`/invoices/${id}`, { method: 'PUT', body: input }),
  updateStatus: (id: number, status: string) =>
    api<Invoice>(`/invoices/${id}/status`, { method: 'PATCH', body: { status } }),
  remove: (id: number) => api(`/invoices/${id}`, { method: 'DELETE' }),
  /** URL unduh PDF (navigasi langsung, bukan fetch). */
  pdfUrl: (id: number) => `/api/invoices/${id}/pdf`
};
