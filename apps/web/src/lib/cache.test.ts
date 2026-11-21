import { describe, it, expect, beforeEach } from 'vitest';
import { cache } from './cache';

describe('cache', () => {
  beforeEach(() => {
    cache.clear();
  });

  it('stores and retrieves data', () => {
    cache.set('key1', { foo: 'bar' });
    expect(cache.get<{ foo: string }>('key1')).toEqual({ foo: 'bar' });
  });

  it('returns undefined for non-existent key', () => {
    expect(cache.get('unknown')).toBeUndefined();
  });

  it('deletes a specific key', () => {
    cache.set('a', 1);
    cache.set('b', 2);
    cache.delete('a');
    expect(cache.get('a')).toBeUndefined();
    expect(cache.get('b')).toBe(2);
  });

  it('clears all keys', () => {
    cache.set('a', 1);
    cache.set('b', 2);
    cache.clear();
    expect(cache.get('a')).toBeUndefined();
    expect(cache.get('b')).toBeUndefined();
  });

  it('deletes every key under a prefix without touching its neighbours', () => {
    cache.set('projects:list:all', []);
    cache.set('projects:list:7', []);
    cache.set('projects:list:9', []);
    cache.set('projects-other', 1);
    cache.deletePrefix('projects:list:');
    expect(cache.get('projects:list:all')).toBeUndefined();
    expect(cache.get('projects:list:7')).toBeUndefined();
    expect(cache.get('projects:list:9')).toBeUndefined();
    expect(cache.get('projects-other')).toBe(1);
  });
});
