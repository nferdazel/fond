import { api } from './api';
import type { Expense, ExpenseInput } from './types';

/** Data & mutasi pengeluaran. */
export const expenseApi = {
  list: (projectId?: number) =>
    api<Expense[]>(projectId ? `/expenses?projectId=${projectId}` : '/expenses'),
  create: (input: ExpenseInput) => api<Expense>('/expenses', { method: 'POST', body: input }),
  update: (id: number, input: ExpenseInput) =>
    api<Expense>(`/expenses/${id}`, { method: 'PUT', body: input }),
  remove: (id: number) => api(`/expenses/${id}`, { method: 'DELETE' })
};
