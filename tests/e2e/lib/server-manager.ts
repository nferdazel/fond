import { spawn, execSync, ChildProcess } from 'node:child_process';
import { resolve } from 'node:path';
import { existsSync } from 'node:fs';

export interface ServerInstance {
  url: string;
  isManaged: boolean;
  stop: () => Promise<void>;
}

export async function isServerAlive(url: string, timeoutMs = 1000): Promise<boolean> {
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    const res = await fetch(`${url}/api/ping`, { signal: controller.signal });
    clearTimeout(timer);
    return res.status === 200;
  } catch {
    return false;
  }
}

export async function ensureServer(customUrl?: string): Promise<ServerInstance> {
  const rootDir = resolve(import.meta.dirname, '../../..');
  const port = process.env.FOND_E2E_PORT || '8099';
  const url = customUrl || process.env.FOND_E2E_URL || `http://127.0.0.1:${port}`;

  if (await isServerAlive(url, 1500)) {
    console.log(`[ServerManager] Found already running fond-api at ${url}`);
    return {
      url,
      isManaged: false,
      stop: async () => {},
    };
  }

  console.log(`[ServerManager] Starting fond-api on port ${port}...`);

  // Ensure DB fond_e2e exists
  try {
    execSync('psql -d postgres -c "CREATE USER fond_app WITH PASSWORD \'fond_app\' SUPERUSER;" 2>/dev/null || true');
    execSync('psql -d postgres -c "DROP DATABASE IF EXISTS fond_e2e WITH (FORCE);" 2>/dev/null || true');
    execSync('psql -d postgres -c "CREATE DATABASE fond_e2e OWNER fond_app;" 2>/dev/null || true');
    console.log('[ServerManager] Reset PostgreSQL database fond_e2e.');
  } catch (err: any) {
    console.warn(`[ServerManager] Warning setting up Postgres: ${err.message}`);
  }

  // Ensure binary exists
  const binPath = resolve(rootDir, 'apps/api/build/fond');
  if (!existsSync(binPath)) {
    console.log('[ServerManager] Building fond binary...');
    execSync('./task build:api', { cwd: rootDir, stdio: 'inherit' });
  }

  const migrationsDir = resolve(rootDir, 'apps/api/db/migration');
  const env: NodeJS.ProcessEnv = {
    ...process.env,
    DB_HOST: process.env.DB_HOST || '127.0.0.1',
    DB_PORT: process.env.DB_PORT || '5432',
    DB_NAME: process.env.DB_NAME || 'fond_e2e',
    DB_USER: process.env.DB_USER || 'fond_app',
    DB_PASSWORD: process.env.DB_PASSWORD || 'fond_app',
    FOND_PROFILE: 'dev',
    FOND_AUTH_COOKIE_SECURE: 'false',
    FOND_MIGRATIONS_DIR: migrationsDir,
    PORT: port,
  };

  const proc: ChildProcess = spawn(binPath, [], {
    env,
    cwd: rootDir,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  proc.stdout?.on('data', (d) => {
    console.log(`[fond:log] ${d.toString().trim()}`);
  });
  proc.stderr?.on('data', (d) => {
    console.error(`[fond:err] ${d.toString().trim()}`);
  });

  // Wait for server to come up
  const startWait = Date.now();
  let up = false;
  while (Date.now() - startWait < 12000) {
    if (await isServerAlive(url, 500)) {
      up = true;
      break;
    }
    await new Promise((r) => setTimeout(r, 200));
  }

  if (!up) {
    proc.kill('SIGKILL');
    throw new Error(`[ServerManager] fond-api failed to start at ${url} within 12 seconds.`);
  }

  console.log(`[ServerManager] fond-api successfully running at ${url}`);

  return {
    url,
    isManaged: true,
    stop: async () => {
      console.log('[ServerManager] Shutting down managed fond-api...');
      proc.kill('SIGTERM');
      await new Promise((r) => setTimeout(r, 500));
      if (!proc.killed) {
        proc.kill('SIGKILL');
      }
    },
  };
}
