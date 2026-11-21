import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { serverApi } from './serverApi';

type FakeSource = {
  readyState: number;
  onerror: (() => void) | null;
  listeners: Record<string, ((ev: MessageEvent) => void)[]>;
  addEventListener: (type: string, fn: (ev: MessageEvent) => void) => void;
  close: () => void;
};

const sources: FakeSource[] = [];

/** Minimal EventSource stand-in: jsdom does not ship one. */
class FakeEventSource {
  static readonly CONNECTING = 0;
  static readonly OPEN = 1;
  static readonly CLOSED = 2;

  readyState = 1;
  onerror: (() => void) | null = null;
  listeners: Record<string, ((ev: MessageEvent) => void)[]> = {};

  constructor(public url: string) {
    sources.push(this as unknown as FakeSource);
  }

  addEventListener(type: string, fn: (ev: MessageEvent) => void) {
    (this.listeners[type] ??= []).push(fn);
  }

  emit(type: string, data = '{}') {
    for (const fn of this.listeners[type] ?? []) fn({ data } as MessageEvent);
  }

  close() {
    this.readyState = 2;
  }
}

describe('serverApi.openStream', () => {
  beforeEach(() => {
    sources.length = 0;
    vi.useFakeTimers();
    vi.stubGlobal('EventSource', FakeEventSource);
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('{}', { status: 200 }))
    );
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it('recreates the stream after the browser closed it on a non-200', () => {
    const states: string[] = [];
    const close = serverApi.openStream(
      () => {},
      (s) => states.push(s)
    );
    expect(sources).toHaveLength(1);

    sources[0].readyState = 2; // CLOSED: the browser will not retry this one
    sources[0].onerror?.();
    expect(states).toEqual(['reconnecting']);

    vi.advanceTimersByTime(2000);
    expect(sources).toHaveLength(2);

    (sources[1] as unknown as FakeEventSource).emit('metrics', '{"host":{},"services":[]}');
    expect(states).toEqual(['reconnecting', 'live']);

    close();
    expect(states).toEqual(['reconnecting', 'live', 'stopped']);
  });

  it('leaves a connection the browser is still retrying alone', () => {
    serverApi.openStream(
      () => {},
      () => {}
    );
    sources[0].readyState = 0; // CONNECTING: EventSource retries by itself
    sources[0].onerror?.();
    vi.advanceTimersByTime(10_000);
    expect(sources).toHaveLength(1);
  });

  it('stops reconnecting once closed by the caller', () => {
    const close = serverApi.openStream(
      () => {},
      () => {}
    );
    sources[0].readyState = 2;
    sources[0].onerror?.();
    close();
    vi.advanceTimersByTime(60_000);
    expect(sources).toHaveLength(1);
  });
});
