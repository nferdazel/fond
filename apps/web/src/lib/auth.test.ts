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
