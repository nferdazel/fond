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
  fromTimeEntries: (input: {
    clientId: number;
    timeEntryIds: number[];
    issuedAt?: string;
    dueDays?: number;
    taxRate?: number;
    notes?: string;
  }) => api<Invoice>('/invoices/from-time-entries', { method: 'POST', body: input }),
  remove: (id: number) => api(`/invoices/${id}`, { method: 'DELETE' })
};
