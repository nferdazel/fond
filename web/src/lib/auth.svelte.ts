import { api, ApiError } from './api';

export type CurrentUser = {
  username: string;
  displayName: string;
  role: string;
};

/**
 * State autentikasi global (Svelte 5 runes).
 *
 * `ready` = sudah selesai cek sesi awal; guard menunggu ini sebelum redirect.
 */
class AuthStore {
  user = $state<CurrentUser | null>(null);
  ready = $state(false);
  needsBootstrap = $state(false);

  async load(): Promise<void> {
    this.ready = false;
    try {
      this.user = await api<CurrentUser>('/auth/me');
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        this.user = null;
        // cek apakah perlu bootstrap
        try {
          const s = await api<{ needed: boolean }>('/auth/bootstrap');
          this.needsBootstrap = s.needed;
        } catch {
          this.needsBootstrap = false;
        }
      } else {
        this.user = null;
      }
    } finally {
      this.ready = true;
    }
  }

  async login(username: string, password: string): Promise<void> {
    this.user = await api<CurrentUser>('/auth/login', {
      method: 'POST',
      body: { username, password }
    });
    this.needsBootstrap = false;
  }

  async bootstrap(
    username: string,
    displayName: string,
    email: string,
    password: string
  ): Promise<void> {
    await api('/auth/bootstrap', {
      method: 'POST',
      body: { username, displayName, email, password }
    });
    this.needsBootstrap = false;
    await this.login(username, password);
  }

  async logout(): Promise<void> {
    try {
      await api('/auth/logout', { method: 'POST' });
    } finally {
      this.user = null;
    }
  }
}

export const auth = new AuthStore();
