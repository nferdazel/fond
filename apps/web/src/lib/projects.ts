import { api } from './api';
import { cache } from './cache';
import type { Project, ProjectInput } from './types';

const PROJECTS_KEY = 'projects:list:all';
/** Every project list lives under this prefix: the all-clients one and each per-client one. */
const PROJECTS_PREFIX = 'projects:list:';

/** Data & mutasi project. */
export const projectApi = {
  getCached: (clientId?: number) =>
    cache.get<Project[]>(clientId ? `projects:list:${clientId}` : PROJECTS_KEY),
  list: async (clientId?: number) => {
    const data = await api<Project[]>(clientId ? `/projects?clientId=${clientId}` : '/projects');
    cache.set(clientId ? `projects:list:${clientId}` : PROJECTS_KEY, data);
    return data;
  },
  get: (id: number) => api<Project>(`/projects/${id}`),
  create: async (input: ProjectInput) => {
    const res = await api<Project>('/projects', { method: 'POST', body: input });
    cache.deletePrefix(PROJECTS_PREFIX);
    cache.delete('summary');
    return res;
  },
  update: async (id: number, input: ProjectInput) => {
    const res = await api<Project>(`/projects/${id}`, { method: 'PUT', body: input });
    cache.deletePrefix(PROJECTS_PREFIX);
    cache.delete('summary');
    return res;
  },
  remove: async (id: number) => {
    const res = await api(`/projects/${id}`, { method: 'DELETE' });
    cache.deletePrefix(PROJECTS_PREFIX);
    cache.delete('summary');
    return res;
  }
};
