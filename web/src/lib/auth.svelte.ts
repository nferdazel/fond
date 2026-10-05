import { api, ApiError, setUnauthorizedHandler } from './api';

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
  /** Penanda sesi berakhir di tengah pemakaian (untuk pesan di halaman login). */
  expired = $state(false);

  /** Panggil sekali di root layout: redirect otomatis saat server balas 401. */
  init() {
    setUnauthorizedHandler(() => {
      if (this.user) {
        this.expired = true;
        this.user = null;
      }
    });
  }

  async load(): Promise<void> {
    this.ready = false;
    try {
      this.user = await api<CurrentUser>('/auth/me', { skipAuthRedirect: true });
      this.expired = false;
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        this.user = null;
        try {
          const s = await api<{ needed: boolean }>('/auth/bootstrap', {
            skipAuthRedirect: true
          });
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
      body: { username, password },
      skipAuthRedirect: true
    });
    this.needsBootstrap = false;
    this.expired = false;
  }

  async bootstrap(
    username: string,
    displayName: string,
    email: string,
    password: string
  ): Promise<void> {
    await api('/auth/bootstrap', {
      method: 'POST',
      body: { username, displayName, email, password },
      skipAuthRedirect: true
    });
    this.needsBootstrap = false;
    await this.login(username, password);
  }

  async logout(): Promise<void> {
    try {
      await api('/auth/logout', { method: 'POST', skipAuthRedirect: true });
    } finally {
      this.user = null;
    }
  }
}

export const auth = new AuthStore();
