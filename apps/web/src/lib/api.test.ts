import { describe, it, expect, vi, afterEach } from 'vitest';
import { ApiError, api, setUnauthorizedHandler } from './api';

afterEach(() => {
  vi.restoreAllMocks();
  setUnauthorizedHandler(() => {});
});

describe('api', () => {
  it('returns parsed JSON on success', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(JSON.stringify({ a: 1 }), { status: 200 }))
    );
    const out = await api<{ a: number }>('/x');
    expect(out).toEqual({ a: 1 });
  });

  it('returns undefined on 204', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(null, { status: 204 }))
    );
    expect(await api('/x')).toBeUndefined();
  });

  it('throws ApiError with server error message on 400', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () => new Response(JSON.stringify({ error: 'name is required' }), { status: 400 })
      )
    );
    await expect(api('/x')).rejects.toMatchObject({ status: 400, message: 'name is required' });
  });

  it('calls unauthorized handler on 401 (and rethrows)', async () => {
    const spy = vi.fn();
    setUnauthorizedHandler(spy);
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('', { status: 401 }))
    );
    await expect(api('/x')).rejects.toBeInstanceOf(ApiError);
    expect(spy).toHaveBeenCalledOnce();
  });

  it('does not call unauthorized handler when skipAuthRedirect', async () => {
    const spy = vi.fn();
    setUnauthorizedHandler(spy);
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('', { status: 401 }))
    );
    await expect(api('/auth/me', { skipAuthRedirect: true })).rejects.toBeInstanceOf(ApiError);
    expect(spy).not.toHaveBeenCalled();
  });
});
