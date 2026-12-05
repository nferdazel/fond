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
  price: number | null;
  hours: number | null;
  currency: string;
  startedAt: string | null;
  endedAt: string | null;
  createdAt: string;
};

export type ProjectInput = {
  clientId: number | null;
  name: string;
  status?: string;
  price?: number | null;
  hours?: number | null;
  currency?: string;
  startedAt?: string | null;
  endedAt?: string | null;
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
  projectId: number | null;
  projectName: string | null;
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
  overdue: boolean;
  items: InvoiceItem[];
};

export type InvoiceItemInput = {
  description: string;
  quantity: number;
  unitPrice: number;
};

export type InvoiceInput = {
  clientId: number | null;
  projectId?: number | null;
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

export type ProjectRow = {
  id: number;
  name: string;
  clientName: string;
  status: string;
};

export type InvoiceRow = {
  id: number;
  number: string;
  clientName: string;
  status: string;
  /** Subtotal before tax. Same value the old `total` carried, named honestly. */
  total: number;
  currency: string;
  subtotal: number;
  taxAmount: number;
  totalWithTax: number;
  paid: number;
  /** `totalWithTax - paid`, never negative. The number the bar is drawn from. */
  remaining: number;
  issuedAt: string;
  dueAt: string;
  lateDays: number;
  overdue: boolean;
  exchangeRate: number;
};

/** Still owed per currency. Never summed across currencies, so no rate is applied. */
export type OutstandingRow = {
  currency: string;
  totalWithTax: number;
  paid: number;
  remaining: number;
  count: number;
};

/** The check register's own counts, computed by the server from `check_result`. */
export type ChecksRow = {
  monitors: number;
  up: number;
  lastRunAt: string | null;
  observedHours: number;
  windowHours: number;
};

export type Summary = {
  clients: number;
  projects: number;
  invoicesDraft: number;
  invoicesSent: number;
  invoicesPaid: number;
  incomeIdr: number;
  activeProjects: ProjectRow[];
  openInvoices: InvoiceRow[];
  outstanding: OutstandingRow[];
  checks: ChecksRow;
};
