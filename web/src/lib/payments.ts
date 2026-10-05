import { api } from './api';
import type { Payment, PaymentInput } from './types';

/** Data & mutasi pembayaran. */
export const paymentApi = {
  list: () => api<Payment[]>('/payments'),
  byInvoice: (invoiceId: number) => api<Payment[]>(`/payments?invoiceId=${invoiceId}`),
  create: (input: PaymentInput) => api<Payment>('/payments', { method: 'POST', body: input }),
  remove: (id: number) => api(`/payments/${id}`, { method: 'DELETE' })
};
