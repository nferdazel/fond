/**
 * Pembungkus fetch ke API fond.
 *
 * - Selalu kirim cookie (credentials: 'include'), sesi berbasis cookie.
 * - Lempar ApiError yang membawa status.
 * - Bila server menjawab 401 pada request biasa (bukan endpoint auth), panggil
 *   listener sesi-habis agar UI bisa mengalihkan ke /login.
 */

export class ApiError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

type ApiOptions = {
  method?: string;
  body?: unknown;
  /** Lewati notifikasi sesi-habis (mis. untuk panggilan /auth/*). */
  skipAuthRedirect?: boolean;
};

/** A half-open connection must not keep a view spinning forever. */
export const REQUEST_TIMEOUT_MS = 15_000;

let onUnauthorized: (() => void) | null = null;

/** Daftarkan handler saat server membalas 401 pada request ber-sesi. */
export function setUnauthorizedHandler(fn: () => void) {
  onUnauthorized = fn;
}

export async function api<T = unknown>(path: string, opts: ApiOptions = {}): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`/api${path}`, {
      method: opts.method ?? 'GET',
      credentials: 'include',
      headers: opts.body ? { 'Content-Type': 'application/json' } : undefined,
      body: opts.body ? JSON.stringify(opts.body) : undefined,
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS)
    });
  } catch (e) {
    // Status 0: the request never got an answer, so there is no HTTP status.
    const timedOut = e instanceof DOMException && e.name === 'TimeoutError';
    throw new ApiError(
      0,
      timedOut
        ? `The server did not answer within ${REQUEST_TIMEOUT_MS / 1000}s.`
        : 'The server could not be reached.'
    );
  }

  if (!res.ok) {
    let message = res.statusText;
    try {
      const data = await res.json();
      if (data?.error) message = data.error;
    } catch {
      // biarkan pesan default
    }
    if (res.status === 401 && !opts.skipAuthRedirect && onUnauthorized) {
      onUnauthorized();
    }
    throw new ApiError(res.status, message);
  }

  if (res.status === 204) return undefined as T;
  const text = await res.text();
  return (text ? JSON.parse(text) : undefined) as T;
}
