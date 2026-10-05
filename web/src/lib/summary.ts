import { api } from './api';
import type { Summary } from './types';

/** Angka ringkasan dashboard. */
export const summaryApi = {
  get: () => api<Summary>('/summary')
};
