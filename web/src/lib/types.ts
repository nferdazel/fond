/**
 * Tipe data untuk API fond.
 */

export type Client = {
  id: number;
  name: string;
  email: string | null;
  phone: string | null;
  address: string | null;
  taxId: string | null;
  defaultCurrency: string;
  notes: string | null;
  createdAt: string;
};

export type ClientInput = {
  name: string;
  email?: string;
  phone?: string;
  address?: string;
  taxId?: string;
  defaultCurrency?: string;
  notes?: string;
};

export type Project = {
  id: number;
  clientId: number;
  clientName: string;
  name: string;
  status: string;
  hourlyRate: number | null;
  currency: string;
  startedAt: string | null;
  endedAt: string | null;
  createdAt: string;
};

export type ProjectInput = {
  clientId: number | null;
  name: string;
  status?: string;
  hourlyRate?: number | null;
  currency?: string;
  startedAt?: string | null;
  endedAt?: string | null;
};

export type TimeEntry = {
  id: number;
  projectId: number;
  projectName: string;
  workDate: string;
  minutes: number;
  description: string | null;
  billable: boolean;
  createdAt: string;
};

export type TimeEntryInput = {
  projectId: number | null;
  workDate: string;
  minutes: number;
  description?: string;
  billable?: boolean;
};

export type BillableRow = {
  timeEntryId: number;
  projectId: number;
  projectName: string;
  hourlyRate: number | null;
  currency: string;
  minutes: number;
};

export type InvoiceItem = {
  id: number;
  description: string;
  quantity: number;
  unitPrice: number;
  amount: number;
  sortOrder: number;
};

export type Invoice = {
  id: number;
  clientId: number;
  clientName: string;
  number: string;
  status: string;
  currency: string;
  exchangeRate: number;
  issuedAt: string;
  dueDays: number;
  taxRate: number;
  notes: string | null;
  createdAt: string;
  subtotal: number;
  taxAmount: number;
  total: number;
  items: InvoiceItem[];
};

export type InvoiceItemInput = {
  description: string;
  quantity: number;
  unitPrice: number;
};

export type InvoiceInput = {
  clientId: number | null;
  currency: string;
  exchangeRate?: number | null;
  issuedAt?: string | null;
  dueDays: number;
  taxRate: number;
  notes?: string;
  items: InvoiceItemInput[];
};

export type Payment = {
  id: number;
  invoiceId: number | null;
  invoiceNumber: string | null;
  paidAt: string;
  amount: number;
  currency: string;
  exchangeRate: number;
  amountIdr: number;
  method: string | null;
  note: string | null;
  createdAt: string;
};

export type PaymentInput = {
  invoiceId: number | null;
  paidAt: string;
  amount: number;
  currency?: string;
  exchangeRate?: number | null;
  method?: string;
  note?: string;
};

export type Expense = {
  id: number;
  projectId: number | null;
  projectName: string | null;
  incurredAt: string;
  description: string;
  amount: number;
  currency: string;
  exchangeRate: number;
  amountIdr: number;
  createdAt: string;
};

export type ExpenseInput = {
  projectId: number | null;
  incurredAt: string;
  description: string;
  amount: number;
  currency?: string;
  exchangeRate?: number | null;
};

export type ServiceHealth = {
  name: string;
  url: string;
  up: boolean;
  status: number;
  millis: number;
};

export type HostMetrics = {
  load1: number;
  load5: number;
  load15: number;
  memTotalKb: number;
  memAvailableKb: number;
  diskTotalBytes: number;
  diskFreeBytes: number;
};

export type ServerStatus = {
  services: ServiceHealth[];
  host: HostMetrics;
};

export type Summary = {
  clients: number;
  projects: number;
  timeEntries: number;
  unbilledEntries: number;
  invoicesDraft: number;
  invoicesSent: number;
  invoicesPaid: number;
  expenses: number;
  incomeIdr: number;
  expenseIdr: number;
};
