import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { auth } from './auth.svelte';
import * as apiModule from './api';

describe('auth.logout', () => {
  beforeEach(() => {
    auth.user = { username: 'owner', displayName: 'Owner', role: 'owner' };
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it('clears the local session even when the server call fails', async () => {
    const spy = vi
      .spyOn(apiModule, 'api')
      .mockRejectedValue(new apiModule.ApiError(502, 'bad gateway'));

    await expect(auth.logout()).resolves.toBeUndefined();
    expect(auth.user).toBeNull();
    expect(spy).toHaveBeenCalledOnce();
  });

  it('clears the stored user key too', async () => {
    localStorage.setItem('fond.user', '{"username":"owner"}');
    vi.spyOn(apiModule, 'api').mockRejectedValue(new apiModule.ApiError(0, 'offline'));

    await auth.logout();
    expect(localStorage.getItem('fond.user')).toBeNull();
  });
});

describe('auth.login', () => {
  afterEach(() => {
    auth.user = null;
    localStorage.clear();
    vi.restoreAllMocks();
  });

  it('sends the authenticator code only when one is given', async () => {
    const spy = vi.spyOn(apiModule, 'api').mockResolvedValue({
      username: 'owner',
      displayName: 'Owner',
      role: 'owner'
    });

    await auth.login('owner', 'long-secret', '123456');
    expect(spy.mock.calls[0][1]?.body).toEqual({
      username: 'owner',
      password: 'long-secret',
      totp: '123456'
    });

    spy.mockClear();
    await auth.login('owner', 'long-secret');
    expect(spy.mock.calls[0][1]?.body).toEqual({ username: 'owner', password: 'long-secret' });
  });
});

describe('auth.init', () => {
  afterEach(() => {
    localStorage.clear();
    vi.restoreAllMocks();
  });

  it('drops a stored profile that has no displayName', () => {
    localStorage.setItem('fond.user', '{"username":"owner"}');
    auth.init();
    expect(auth.user).toBeNull();
    expect(localStorage.getItem('fond.user')).toBeNull();
  });

  it('drops stored JSON that is not an object', () => {
    localStorage.setItem('fond.user', '"owner"');
    auth.init();
    expect(auth.user).toBeNull();
  });

  it('keeps a well-formed stored profile', () => {
    localStorage.setItem(
      'fond.user',
      JSON.stringify({ username: 'owner', displayName: 'Owner', role: 'owner' })
    );
    auth.init();
    expect(auth.user?.displayName).toBe('Owner');
  });
});
