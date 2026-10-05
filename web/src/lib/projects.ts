import { api } from './api';
import type { Project, ProjectInput } from './types';

/** Data & mutasi project. */
export const projectApi = {
  list: (clientId?: number) =>
    api<Project[]>(clientId ? `/projects?clientId=${clientId}` : '/projects'),
  get: (id: number) => api<Project>(`/projects/${id}`),
  create: (input: ProjectInput) => api<Project>('/projects', { method: 'POST', body: input }),
  update: (id: number, input: ProjectInput) =>
    api<Project>(`/projects/${id}`, { method: 'PUT', body: input }),
  remove: (id: number) => api(`/projects/${id}`, { method: 'DELETE' })
};
