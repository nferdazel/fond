import { api, ApiError, setUnauthorizedHandler } from './api';
import { cache } from './cache';

export type CurrentUser = {
  username: string;
  displayName: string;
  role: string;
};

const USER_STORAGE_KEY = 'fond.user';

/**
 * A stored profile is user data, not a promise: an old or hand-edited entry
 * must be dropped, not handed to the shell (`displayName.charAt(0)`).
 */
function parseStoredUser(raw: string): CurrentUser | null {
  try {
    const v: unknown = JSON.parse(raw);
    if (!v || typeof v !== 'object') return null;
    const { username, displayName, role } = v as Record<string, unknown>;
    if (typeof username !== 'string' || typeof displayName !== 'string') return null;
    return { username, displayName, role: typeof role === 'string' ? role : '' };
  } catch {
    return null;
  }
}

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
  /** The first session check failed without an answer (timeout, offline). */
  bootFailed = $state(false);

  /** Panggil sekali di root layout: redirect otomatis saat server balas 401. */
  init() {
    try {
      const stored = localStorage.getItem(USER_STORAGE_KEY);
      if (stored) {
        const parsed = parseStoredUser(stored);
        if (parsed) {
          this.user = parsed;
          this.ready = true;
        } else {
          localStorage.removeItem(USER_STORAGE_KEY);
        }
      }
    } catch {
      // abaikan bila localStorage tidak tersedia
    }

    setUnauthorizedHandler(() => {
      if (this.user) {
        this.expired = true;
        this.user = null;
        try {
          localStorage.removeItem(USER_STORAGE_KEY);
        } catch {}
        cache.clear();
      }
    });
  }

  async load(): Promise<void> {
    if (!this.user) {
      this.ready = false;
    }
    this.bootFailed = false;
    try {
      this.user = await api<CurrentUser>('/auth/me', { skipAuthRedirect: true });
      this.expired = false;
      try {
        localStorage.setItem(USER_STORAGE_KEY, JSON.stringify(this.user));
      } catch {}
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        this.user = null;
        try {
          localStorage.removeItem(USER_STORAGE_KEY);
        } catch {}
        cache.clear();
        try {
          const s = await api<{ needed: boolean }>('/auth/bootstrap', {
            skipAuthRedirect: true
          });
          this.needsBootstrap = s.needed;
        } catch {
          this.needsBootstrap = false;
        }
      } else if (e instanceof ApiError && e.status === 0) {
        // No answer at all: the boot screen names it instead of a blank app.
        this.bootFailed = true;
      } else if (!this.user) {
        this.user = null;
      }
    } finally {
      this.ready = true;
    }
  }

  async login(username: string, password: string, totp = ''): Promise<void> {
    const code = totp.trim();
    this.user = await api<CurrentUser>('/auth/login', {
      method: 'POST',
      body: code ? { username, password, totp: code } : { username, password },
      skipAuthRedirect: true
    });
    this.needsBootstrap = false;
    this.expired = false;
    try {
      localStorage.setItem(USER_STORAGE_KEY, JSON.stringify(this.user));
    } catch {}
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
    } catch {
      // Signing out locally is the point; a failed server call must not surface
      // as an unhandled rejection.
    } finally {
      this.user = null;
      try {
        localStorage.removeItem(USER_STORAGE_KEY);
      } catch {}
      cache.clear();
    }
  }
}

export const auth = new AuthStore();
