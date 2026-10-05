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
