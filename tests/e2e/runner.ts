#!/usr/bin/env node
/**
 * Fond E2E Test Suite Runner
 *
 * Comprehensive end-to-end user journey tests across the fond platform:
 * - Flow 1: Auth Lifecycle
 * - Flow 2: Work Management
 * - Flow 3: Billing & Invoice
 * - Flow 4: Server & Monitor Observability
 */

import { TestHttpClient } from './lib/client.ts';
import { LatencyStats } from './lib/stats.ts';
import { ensureServer } from './lib/server-manager.ts';
import type { ServerInstance } from './lib/server-manager.ts';
import { runJourneyAuth } from './journeys/journey_auth.ts';
import { runJourneyWork } from './journeys/journey_work.ts';
import { runJourneyBilling } from './journeys/journey_billing.ts';
import { runJourneyObservability } from './journeys/journey_observability.ts';

interface JourneyResult {
  name: string;
  flow: string;
  passed: boolean;
  durationMs: number;
  error?: string;
}

async function main() {
  const args = process.argv.slice(2);
  let customUrl: string | undefined = undefined;
  let filter: string | undefined = undefined;

  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--url' && args[i + 1]) {
      customUrl = args[i + 1];
      i++;
    } else if (args[i] === '--filter' && args[i + 1]) {
      filter = args[i + 1].toLowerCase();
      i++;
    }
  }

  console.log('╔════════════════════════════════════════════════════════╗');
  console.log('║           FOND END-TO-END INTEGRATION TEST SUITE       ║');
  console.log('╚════════════════════════════════════════════════════════╝');
  console.log(`Node runtime: ${process.version}`);
  console.log(`Started at  : ${new Date().toISOString()}`);

  let serverInstance: ServerInstance | null = null;
  const stats = new LatencyStats();
  const journeyResults: JourneyResult[] = [];
  const suiteStartTime = performance.now();

  try {
    serverInstance = await ensureServer(customUrl);
    const client = new TestHttpClient(serverInstance.url, stats);

    // Flow 1: Auth Lifecycle
    if (!filter || filter.includes('auth') || filter.includes('1')) {
      const start = performance.now();
      try {
        await runJourneyAuth(client);
        journeyResults.push({
          name: 'Journey A: Auth Lifecycle',
          flow: 'Flow 1',
          passed: true,
          durationMs: Math.round(performance.now() - start),
        });
      } catch (err: any) {
        journeyResults.push({
          name: 'Journey A: Auth Lifecycle',
          flow: 'Flow 1',
          passed: false,
          durationMs: Math.round(performance.now() - start),
          error: err.stack || err.message,
        });
        // Keep going: one failing journey must not hide the state of the other
        // three, or a gate run reports one bug per attempt.
      }
    }

    // Flow 2: Work Management
    if (!filter || filter.includes('work') || filter.includes('2')) {
      const start = performance.now();
      try {
        await runJourneyWork(client);
        journeyResults.push({
          name: 'Journey B: Work Management',
          flow: 'Flow 2',
          passed: true,
          durationMs: Math.round(performance.now() - start),
        });
      } catch (err: any) {
        journeyResults.push({
          name: 'Journey B: Work Management',
          flow: 'Flow 2',
          passed: false,
          durationMs: Math.round(performance.now() - start),
          error: err.stack || err.message,
        });
        // Keep going: one failing journey must not hide the state of the other
        // three, or a gate run reports one bug per attempt.
      }
    }

    // Flow 3: Billing & Invoice
    if (!filter || filter.includes('bill') || filter.includes('invoice') || filter.includes('3')) {
      const start = performance.now();
      try {
        await runJourneyBilling(client);
        journeyResults.push({
          name: 'Journey C: Billing & Invoice',
          flow: 'Flow 3',
          passed: true,
          durationMs: Math.round(performance.now() - start),
        });
      } catch (err: any) {
        journeyResults.push({
          name: 'Journey C: Billing & Invoice',
          flow: 'Flow 3',
          passed: false,
          durationMs: Math.round(performance.now() - start),
          error: err.stack || err.message,
        });
        // Keep going: one failing journey must not hide the state of the other
        // three, or a gate run reports one bug per attempt.
      }
    }

    // Flow 4: Server & Monitor Observability
    if (!filter || filter.includes('server') || filter.includes('monitor') || filter.includes('4')) {
      const start = performance.now();
      try {
        await runJourneyObservability(client);
        journeyResults.push({
          name: 'Journey D: Server & Observability',
          flow: 'Flow 4',
          passed: true,
          durationMs: Math.round(performance.now() - start),
        });
      } catch (err: any) {
        journeyResults.push({
          name: 'Journey D: Server & Observability',
          flow: 'Flow 4',
          passed: false,
          durationMs: Math.round(performance.now() - start),
          error: err.stack || err.message,
        });
        // Keep going: one failing journey must not hide the state of the other
        // three, or a gate run reports one bug per attempt.
      }
    }
  } catch (err: any) {
    console.error('\n❌ E2E TEST RUNNER ENCOUNTERED AN ERROR:');
    console.error(err);
  } finally {
    if (serverInstance && serverInstance.managed) {
      await serverInstance.stop();
    }
  }

  const totalDuration = Math.round(performance.now() - suiteStartTime);
  const allPassed = journeyResults.length > 0 && journeyResults.every((r) => r.passed);

  console.log('\n======================================================');
  console.log('              FINAL E2E EXECUTION REPORT             ');
  console.log('======================================================');
  console.log(`Total Suite Duration : ${(totalDuration / 1000).toFixed(2)}s\n`);

  console.log('JOURNEYS TEST SUMMARY:');
  for (const r of journeyResults) {
    const icon = r.passed ? '✅ PASSED' : '❌ FAILED';
    console.log(`  ${icon} | ${r.flow.padEnd(6)} | ${r.name.padEnd(35)} | ${r.durationMs}ms`);
    if (r.error) {
      console.log(`         Error: ${r.error.split('\n')[0]}`);
    }
  }

  console.log('\n' + stats.formatTable());

  if (allPassed) {
    console.log('\n🎉 ALL END-TO-END FLOWS COMPLETED WITH 100% PASS RATE!\n');
    process.exit(0);
  } else {
    console.log('\n💥 E2E SUITE FAILED.\n');
    process.exit(1);
  }
}

main();
