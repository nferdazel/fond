import { describe, it, expect, vi, afterEach } from 'vitest';
import { ApiError, api, setUnauthorizedHandler, REQUEST_TIMEOUT_MS } from './api';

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

  it('turns a timeout into status 0 instead of hanging', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new DOMException('timed out', 'TimeoutError');
      })
    );
    await expect(api('/x')).rejects.toMatchObject({
      status: 0,
      message: `The server did not answer within ${REQUEST_TIMEOUT_MS / 1000}s.`
    });
  });

  it('turns a network failure into status 0', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('Failed to fetch');
      })
    );
    await expect(api('/x')).rejects.toMatchObject({ status: 0 });
  });

  it('passes a timeout signal to fetch', async () => {
    const spy = vi.fn(async (_url: string, _init?: RequestInit) => new Response('{}'));
    vi.stubGlobal('fetch', spy);
    await api('/x');
    expect(spy.mock.calls[0]?.[1]?.signal).toBeInstanceOf(AbortSignal);
  });
});
