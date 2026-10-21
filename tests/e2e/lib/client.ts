import { LatencyStats } from './stats.ts';

export interface RequestOptions {
  headers?: Record<string, string>;
  body?: unknown;
  sendCookie?: boolean;
  saveCookie?: boolean;
}

export interface HttpResponse<T = any> {
  status: number;
  statusText: string;
  headers: Headers;
  data: T;
  rawText: string;
  durationMs: number;
  contentType: string;
}

export class TestHttpClient {
  private baseUrl: string;
  private cookies: Map<string, string> = new Map();
  public stats: LatencyStats;

  constructor(baseUrl: string, stats?: LatencyStats) {
    this.baseUrl = baseUrl.replace(/\/+$/, '');
    this.stats = stats || new LatencyStats();
  }

  setCookie(name: string, value: string) {
    this.cookies.set(name, value);
  }

  getCookie(name: string): string | undefined {
    return this.cookies.get(name);
  }

  clearCookies() {
    this.cookies.clear();
  }

  private getCookieHeader(): string {
    const pairs: string[] = [];
    for (const [name, val] of this.cookies.entries()) {
      pairs.push(`${name}=${val}`);
    }
    return pairs.join('; ');
  }

  private parseSetCookie(headerValue: string | null) {
    if (!headerValue) return;
    // Header could contain multiple cookies separated by comma (or multiple Set-Cookie)
    // Format: name=value; Path=/; HttpOnly; ...
    const parts = headerValue.split(';');
    if (parts.length > 0) {
      const [nameVal] = parts;
      const eqIdx = nameVal.indexOf('=');
      if (eqIdx > 0) {
        const name = nameVal.substring(0, eqIdx).trim();
        const val = nameVal.substring(eqIdx + 1).trim();
        // Check for expiration / Max-Age=0
        const isExpired = parts.some(p => {
          const lower = p.trim().toLowerCase();
          return lower === 'max-age=0' || lower.startsWith('expires=thu, 01 jan 1970');
        });
        if (isExpired || val === '' || val === 'deleted') {
          this.cookies.delete(name);
        } else {
          this.cookies.set(name, val);
        }
      }
    }
  }

  async request<T = any>(
    name: string,
    method: string,
    path: string,
    options: RequestOptions = {}
  ): Promise<HttpResponse<T>> {
    const url = `${this.baseUrl}${path.startsWith('/') ? path : '/' + path}`;
    const headers: Record<string, string> = {
      ...options.headers,
    };

    if (options.sendCookie !== false && this.cookies.size > 0) {
      headers['Cookie'] = this.getCookieHeader();
    }

    let bodyStr: string | undefined = undefined;
    if (options.body !== undefined) {
      if (typeof options.body === 'string') {
        bodyStr = options.body;
      } else {
        bodyStr = JSON.stringify(options.body);
        if (!headers['Content-Type']) {
          headers['Content-Type'] = 'application/json';
        }
      }
    }

    const start = performance.now();
    let res: Response;
    try {
      res = await fetch(url, {
        method,
        headers,
        body: bodyStr,
      });
    } catch (err: any) {
      const end = performance.now();
      const durationMs = end - start;
      this.stats.record({
        name,
        method,
        url: path,
        status: 0,
        durationMs,
        timestamp: Date.now(),
      });
      throw new Error(`Fetch failed for [${method}] ${url}: ${err.message}`);
    }

    const end = performance.now();
    const durationMs = Math.round((end - start) * 100) / 100;

    this.stats.record({
      name,
      method,
      url: path,
      status: res.status,
      durationMs,
      timestamp: Date.now(),
    });

    if (options.saveCookie !== false) {
      // res.headers.getSetCookie exists in Node 18+
      if (typeof (res.headers as any).getSetCookie === 'function') {
        const cookies = (res.headers as any).getSetCookie();
        for (const c of cookies) {
          this.parseSetCookie(c);
        }
      } else {
        this.parseSetCookie(res.headers.get('set-cookie'));
      }
    }

    const contentType = res.headers.get('content-type') || '';
    const rawText = await res.text();

    let data: any = undefined;
    if (rawText.length > 0) {
      if (contentType.includes('application/json') || rawText.startsWith('{') || rawText.startsWith('[')) {
        try {
          data = JSON.parse(rawText);
        } catch {
          data = rawText;
        }
      } else {
        data = rawText;
      }
    }

    return {
      status: res.status,
      statusText: res.statusText,
      headers: res.headers,
      data: data as T,
      rawText,
      durationMs,
      contentType,
    };
  }

  get<T = any>(name: string, path: string, options?: RequestOptions) {
    return this.request<T>(name, 'GET', path, options);
  }

  post<T = any>(name: string, path: string, body?: unknown, options?: RequestOptions) {
    return this.request<T>(name, 'POST', path, { ...options, body });
  }

  put<T = any>(name: string, path: string, body?: unknown, options?: RequestOptions) {
    return this.request<T>(name, 'PUT', path, { ...options, body });
  }

  patch<T = any>(name: string, path: string, body?: unknown, options?: RequestOptions) {
    return this.request<T>(name, 'PATCH', path, { ...options, body });
  }

  delete<T = any>(name: string, path: string, options?: RequestOptions) {
    return this.request<T>(name, 'DELETE', path, options);
  }

  async getBinary(
    name: string,
    path: string,
    options: RequestOptions = {}
  ): Promise<{ status: number; headers: Headers; buffer: Buffer; durationMs: number; contentType: string }> {
    const url = `${this.baseUrl}${path.startsWith('/') ? path : '/' + path}`;
    const headers: Record<string, string> = { ...options.headers };
    if (options.sendCookie !== false && this.cookies.size > 0) {
      headers['Cookie'] = this.getCookieHeader();
    }

    const start = performance.now();
    const res = await fetch(url, { method: 'GET', headers });
    const arrayBuffer = await res.arrayBuffer();
    const end = performance.now();
    const durationMs = Math.round((end - start) * 100) / 100;

    this.stats.record({
      name,
      method: 'GET',
      url: path,
      status: res.status,
      durationMs,
      timestamp: Date.now(),
    });

    return {
      status: res.status,
      headers: res.headers,
      buffer: Buffer.from(arrayBuffer),
      durationMs,
      contentType: res.headers.get('content-type') || '',
    };
  }
}
