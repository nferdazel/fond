import { TestHttpClient } from '../lib/client.ts';
import { assert, assertEqual, assertContains } from '../lib/assertions.ts';

export async function runJourneyObservability(client: TestHttpClient): Promise<void> {
  console.log('\n======================================================');
  console.log('  FLOW 4: SERVER & MONITOR OBSERVABILITY (JOURNEY D)');
  console.log('======================================================');

  // 1. Server Status retrieval
  console.log('-> [4.1] Retrieving server host metrics and services status (/api/server/status)...');
  const serverStatus = await client.get('Get server status', '/api/server/status');
  assertEqual(serverStatus.status, 200, 'Server status HTTP code');
  
  const host = serverStatus.data.host;
  assert(host !== undefined && typeof host === 'object', 'host metrics object present');
  console.log(`   Host Metrics: load1=${host.load1}, memTotalKb=${host.memTotalKb}, diskTotalBytes=${host.diskTotalBytes}`);

  assert(typeof host.load1 === 'number' && host.load1 >= 0, 'load1 is non-negative number');
  assert(typeof host.load5 === 'number' && host.load5 >= 0, 'load5 is non-negative number');
  assert(typeof host.load15 === 'number' && host.load15 >= 0, 'load15 is non-negative number');
  assert(typeof host.memTotalKb === 'number' && host.memTotalKb >= 0, 'memTotalKb is non-negative number');
  assert(typeof host.memAvailableKb === 'number' && host.memAvailableKb >= 0, 'memAvailableKb is non-negative number');
  assert(typeof host.diskTotalBytes === 'number' && host.diskTotalBytes >= 0, 'diskTotalBytes is non-negative number');
  assert(typeof host.diskFreeBytes === 'number' && host.diskFreeBytes >= 0, 'diskFreeBytes is non-negative number');

  const services = serverStatus.data.services;
  assert(Array.isArray(services), 'services is an array');

  // 2. Server Metrics SSE Stream (/api/server/stream)
  console.log('-> [4.2] Connecting to Server Metrics SSE Stream (/api/server/stream)...');
  const sseStart = performance.now();
  const controller = new AbortController();
  const streamTimeout = setTimeout(() => controller.abort(), 6000);

  try {
    const sseUrl = `${(client as any).baseUrl}/api/server/stream`;
    const cookie = client.getCookie('fond_session');
    const sseHeaders: Record<string, string> = {};
    if (cookie) sseHeaders['Cookie'] = `fond_session=${cookie}`;

    const sseRes = await fetch(sseUrl, {
      headers: sseHeaders,
      signal: controller.signal,
    });

    assertEqual(sseRes.status, 200, 'SSE stream connection status');
    const sseCt = sseRes.headers.get('content-type') || '';
    assert(sseCt.includes('text/event-stream'), `SSE Content-Type should be text/event-stream, got: ${sseCt}`);

    const reader = sseRes.body?.getReader();
    assert(reader !== undefined, 'SSE stream reader available');

    let streamDataReceived = false;
    let accumulatedText = '';

    while (!streamDataReceived && performance.now() - sseStart < 5000) {
      const { value, done } = await reader.read();
      if (done) break;
      accumulatedText += new TextDecoder().decode(value);

      if (accumulatedText.includes('data:')) {
        const lines = accumulatedText.split('\n');
        for (const line of lines) {
          if (line.startsWith('data:')) {
            const jsonText = line.substring(5).trim();
            if (jsonText.length > 0) {
              const parsed = JSON.parse(jsonText);
              assert(typeof parsed.at === 'number' && parsed.at > 0, 'SSE event contains timestamp at');
              assert(parsed.host !== undefined, 'SSE event contains host object');
              streamDataReceived = true;
              console.log(`   Received valid SSE stream event: at=${parsed.at}, host.load1=${parsed.host.load1}`);
              break;
            }
          }
        }
      }
    }

    assert(streamDataReceived, 'Successfully received and parsed SSE event frame');
    await reader.cancel();
  } finally {
    clearTimeout(streamTimeout);
    controller.abort();
  }

  // 3. Monitor Management & Probes
  console.log('-> [4.3] Listing initial monitors (/api/monitors and /api/monitors/raw)...');
  const monitorsList = await client.get('Get monitors list', '/api/monitors');
  assertEqual(monitorsList.status, 200, 'Monitors list status');
  assert(Array.isArray(monitorsList.data), 'Monitors response is an array');

  const rawMonitors = await client.get('Get raw monitors list', '/api/monitors/raw');
  assertEqual(rawMonitors.status, 200, 'Raw monitors list status');
  assert(Array.isArray(rawMonitors.data), 'Raw monitors response is an array');

  console.log('-> [4.4] Creating new push-based health probe monitor...');
  const probeName = `E2E Probe ${Date.now()}`;
  const createMonRes = await client.post('Create push monitor probe', '/api/monitors', {
    name: probeName,
    url: 'e2e-worker-probe',
    kind: 'push',
    intervalSec: 300,
  });
  assertEqual(createMonRes.status, 201, 'Monitor creation status 201');
  const monitorId = createMonRes.data.id;
  assert(typeof monitorId === 'number' && monitorId > 0, 'Monitor has valid ID');

  // pushToken is exposed on /api/monitors status list
  const monStatusRes = await client.get('Get monitors to retrieve pushToken', '/api/monitors');
  const createdMon = monStatusRes.data.find((m: any) => m.id === monitorId);
  assert(createdMon !== undefined, 'Created monitor exists in /api/monitors');
  const pushToken = createdMon.pushToken;
  assert(typeof pushToken === 'string' && pushToken.length > 10, 'Push monitor has valid pushToken');
  console.log(`   Created Push Monitor ID: ${monitorId}, Push Token: ${pushToken.substring(0, 10)}...`);

  // 4. Heartbeat Push Execution (Public Endpoint)
  console.log('-> [4.5] Sending invalid heartbeat push token (verifying 404)...');
  const invalidHeartbeat = await client.post(
    'Heartbeat push invalid token',
    '/api/monitor-heartbeat/completely-bogus-token-xyz',
    undefined,
    { sendCookie: false }
  );
  assertEqual(invalidHeartbeat.status, 404, 'Invalid push token must return 404');
  assertContains(invalidHeartbeat.data?.error || invalidHeartbeat.rawText, 'unknown token');

  console.log('-> [4.6] Sending legitimate heartbeat push...');
  const heartbeatRes = await client.post(
    'Heartbeat push valid token',
    `/api/monitor-heartbeat/${pushToken}`,
    undefined,
    { sendCookie: false }
  );
  assertEqual(heartbeatRes.status, 200, 'Valid heartbeat push must return 200');
  assertEqual(heartbeatRes.data?.ok, true, 'Heartbeat response ok: true');

  const heartbeatAgain = await client.post(
    'Heartbeat push repeated',
    `/api/monitor-heartbeat/${pushToken}`,
    undefined,
    { sendCookie: false },
  );
  assertEqual(heartbeatAgain.status, 200, 'A repeated heartbeat stays 200 (idempotent)');

  // 5. Monitor state after a heartbeat
  //    `up`/`checkedAt` come from the newest `check_result`, which the scheduler
  //    round writes; a heartbeat only touches `push_heartbeat.last_seen_at`. So
  //    the honest assertion here is that the API does not invent state: a monitor
  //    with no recorded check reports null/unknown. Derivation is covered by
  //    t24_scheduler, not by this journey.
  console.log('-> [4.7] Verifying a heartbeat does not fabricate check state...');
  const updatedMonitors = await client.get('Get monitors after heartbeat', '/api/monitors');
  assertEqual(updatedMonitors.status, 200, 'Monitors status after heartbeat');

  const ourMonitor = updatedMonitors.data.find((m: any) => m.id === monitorId);
  assert(ourMonitor !== undefined, 'Created monitor present in monitors list');
  assertEqual(ourMonitor.active, true, 'Monitor active should be true');
  assertEqual(ourMonitor.up, null, 'A heartbeat alone must not set up');
  assertEqual(ourMonitor.checkedAt, null, 'A heartbeat alone must not set checkedAt');
  assertEqual(ourMonitor.uptime24h, -1, 'No checks recorded means uptime is unknown (-1)');
  assertEqual(
    ourMonitor.pushToken,
    pushToken,
    'The push token is stable across reads (heartbeat did not rotate it)',
  );

  // 6. Monitor Active Toggle & Deletion
  console.log('-> [4.8] Deactivating monitor probe (active: false)...');
  const deactRes = await client.put('Deactivate monitor probe', `/api/monitors/${monitorId}/active`, {
    active: false,
  });
  assertEqual(deactRes.status, 204, 'Deactivate monitor returns 204 No Content');

  const rawAfterDeact = await client.get('Get raw monitors after deactivation', '/api/monitors/raw');
  const deactMon = rawAfterDeact.data.find((m: any) => m.id === monitorId);
  assert(deactMon !== undefined, 'Monitor still present in raw monitors');
  assertEqual(deactMon.active, false, 'Monitor active flag is false');

  console.log('-> [4.9] Deleting monitor probe...');
  const delMonRes = await client.delete('Delete monitor probe', `/api/monitors/${monitorId}`);
  assertEqual(delMonRes.status, 204, 'Delete monitor returns 204 No Content');

  const rawAfterDel = await client.get('Get raw monitors after deletion', '/api/monitors/raw');
  const deletedMon = rawAfterDel.data.find((m: any) => m.id === monitorId);
  assert(deletedMon === undefined, 'Deleted monitor no longer exists in monitors list');

  console.log('✓ Flow 4 (Server & Monitor Observability) passed 100%!\n');
}
