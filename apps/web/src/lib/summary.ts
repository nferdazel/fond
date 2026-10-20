import { api } from './api';
import { cache } from './cache';
import type { Summary } from './types';

const SUMMARY_KEY = 'summary';

/** Angka ringkasan dashboard. */
export const summaryApi = {
  getCached: () => cache.get<Summary>(SUMMARY_KEY),
  get: async () => {
    const data = await api<Summary>('/summary');
    cache.set(SUMMARY_KEY, data);
    return data;
  }
};
