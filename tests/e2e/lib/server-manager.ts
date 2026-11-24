import { spawn, execSync, execFileSync, ChildProcess } from 'node:child_process';
import { resolve } from 'node:path';
import { existsSync } from 'node:fs';

export interface ServerInstance {
  url: string;
  port: number;
  /** True only when this process spawned the binary, so only then may it stop it. */
  managed: boolean;
  stop: () => Promise<void>;
}

function defaultPsqlCommand(): string {
  if (process.env.FOND_E2E_PSQL) return process.env.FOND_E2E_PSQL;
  try {
    execSync('command -v psql', { stdio: 'ignore' });
    return 'psql';
  } catch {
    return 'docker exec -i pg18 psql -U postgres';
  }
}

/**
 * Ensures fond-api is running.
 * If customUrl is provided (e.g. from env), assumes server is already managed externally.
 * Otherwise, compiles (if missing) and starts fond-api on a test port.
 */
export async function ensureServer(customUrl?: string): Promise<ServerInstance> {
  if (customUrl) {
    console.log(`[ServerManager] Using external fond-api at ${customUrl}`);
    return {
      url: customUrl.replace(/\/+$/, ''),
      port: Number(new URL(customUrl).port) || 80,
      managed: false,
      stop: async () => {},
    };
  }

  const rootDir = resolve(import.meta.dirname, '../../..');
  const port = Number(process.env.TEST_PORT) || 8099;
  const baseUrl = `http://127.0.0.1:${port}`;

  if (await isPortInUse(port)) {
    // Silently reusing whatever listens here was how a run could test a binary
    // from an older commit against a database it never reset: green, and about
    // the wrong code. An existing server is only acceptable when it was named
    // explicitly with --url.
    throw new Error(
      `[ServerManager] Something already answers on 127.0.0.1:${port}. ` +
        'A leftover server would be tested instead of the current build. ' +
        'Stop it, set TEST_PORT, or pass --url to test a server you manage yourself.',
    );
  }

  console.log(`[ServerManager] Starting fond-api on port ${port}...`);

  // Ensure DB fond_e2e exists. psql is not on PATH on every dev machine (Kiri runs
  // Postgres inside the pg18 container), so defaultPsqlCommand() detects psql or falls
  // back to pg18 docker container, with FOND_E2E_PSQL as explicit override.
  const [psqlBin, ...psqlPrefix] = defaultPsqlCommand().trim().split(/\s+/);
  const psql = (sql: string) =>
    execFileSync(psqlBin, [...psqlPrefix, '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-c', sql], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  try {
    psql(
      "DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'fond_app') THEN CREATE USER fond_app WITH PASSWORD 'fond_app' SUPERUSER; END IF; END $$;",
    );
    psql('DROP DATABASE IF EXISTS fond_e2e WITH (FORCE);');
    psql('CREATE DATABASE fond_e2e OWNER fond_app;');
    console.log('[ServerManager] Reset PostgreSQL database fond_e2e.');
  } catch (err: any) {
    throw new Error(
      `[ServerManager] Could not reset PostgreSQL database fond_e2e: ${(err.stderr || err.message || '').toString().trim()}. ` +
        'Set FOND_E2E_PSQL if psql is not on PATH, e.g. FOND_E2E_PSQL="docker exec -i pg18 psql -U postgres".',
    );
  }

  // Ensure binary exists
  const binPath = resolve(rootDir, 'apps/api/build/fond');
  if (!existsSync(binPath)) {
    console.log('[ServerManager] Building fond binary...');
    execSync('./task build:api', { cwd: rootDir, stdio: 'inherit' });
  }

  const migrationsDir = resolve(rootDir, 'apps/api/db/migration');
  // Names come from apps/api/src/config.nim, not from memory: the harness used
  // to set DB_PASS/FOND_PORT/JWT_SECRET, none of which config reads, so the
  // binary silently fell back to PORT=8099 and the password sentinel. It only
  // worked on the default port against a trust-auth database.
  const env: NodeJS.ProcessEnv = {
    ...process.env,
    DB_HOST: process.env.DB_HOST || '127.0.0.1',
    DB_PORT: process.env.DB_PORT || '5432',
    DB_NAME: process.env.DB_NAME || 'fond_e2e',
    DB_USER: process.env.DB_USER || 'fond_app',
    DB_PASSWORD: process.env.DB_PASSWORD || 'fond_app',
    PORT: String(port),
    FOND_MIGRATIONS_DIR: migrationsDir,
    FOND_PROFILE: 'dev',
    FOND_SCHEDULER_ENABLED: 'true',
  };

  const child = spawn(binPath, [], {
    env,
    cwd: rootDir,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  child.stdout?.on('data', (d) => {
    const msg = d.toString().trim();
    if (process.env.DEBUG) console.log(`[fond:out] ${msg}`);
  });

  child.stderr?.on('data', (d) => {
    const msg = d.toString().trim();
    if (process.env.DEBUG || msg.includes('ERROR') || msg.includes('INFO')) {
      console.log(`[fond:log] ${msg}`);
    }
  });

  // Wait for healthz
  // 30 x 100ms = 3s was too short for the case the harness itself creates: it
  // drops `fond_e2e` first, so the binary applies all 15 migrations before it
  // listens. Measured on 2026-11-24: 1.3s with a migrated database, over 3.1s with
  // an empty one, so the harness killed a server that was working correctly and
  // reported it as "failed to start". 20s keeps the failure real (a binary that
  // never listens still fails) without racing the migrations it asked for.
  const maxAttempts = 200;
  for (let i = 0; i < maxAttempts; i++) {
    try {
      const res = await fetch(`${baseUrl}/api/ping`);
      if (res.ok) {
        console.log(`[ServerManager] fond-api successfully running at ${baseUrl}`);
        break;
      }
    } catch {
      // ignore retry
    }
    await new Promise((r) => setTimeout(r, 100));
    if (i === maxAttempts - 1) {
      child.kill('SIGKILL');
      throw new Error(
        `[ServerManager] fond-api failed to start on port ${port} within ${maxAttempts / 10}s`,
      );
    }
  }

  return {
    url: baseUrl,
    port,
    managed: true,
    stop: async () => {
      if (child.exitCode !== null || child.signalCode !== null) return;
      console.log('[ServerManager] Shutting down managed fond-api...');
      const exited = new Promise<void>((resolveExit) => child.once('exit', () => resolveExit()));
      child.kill('SIGTERM');
      // `child.killed` only reports that a signal was sent, so waiting for the
      // exit event is what actually proves the port is free again.
      const stopped = await Promise.race([
        exited.then(() => true),
        new Promise<boolean>((r) => setTimeout(() => r(false), 3000)),
      ]);
      if (!stopped) {
        child.kill('SIGKILL');
        await exited;
      }
    },
  };
}

async function isPortInUse(port: number): Promise<boolean> {
  try {
    const res = await fetch(`http://127.0.0.1:${port}/api/ping`);
    return res.ok;
  } catch {
    return false;
  }
}
