import { TestHttpClient } from '../lib/client.ts';
import { assert, assertEqual, assertContains } from '../lib/assertions.ts';

export interface AuthContext {
  username: string;
  password: string;
  displayName: string;
  email: string;
}

export const TEST_AUTH: AuthContext = {
  username: 'e2e_owner',
  password: 'E2ePassword123!',
  displayName: 'E2E Suite Owner',
  email: 'e2e-suite@fond.local',
};

export async function runJourneyAuth(client: TestHttpClient): Promise<void> {
  console.log('\n======================================================');
  console.log('  FLOW 1: AUTH LIFECYCLE (JOURNEY A)');
  console.log('======================================================');

  // 1. Guard verification: protected routes reject unauthenticated requests
  console.log('-> [1.1] Testing protected route access guards without session...');
  client.clearCookies();

  const protectedEndpoints = [
    { name: 'Clients list guard', path: '/api/clients' },
    { name: 'Projects list guard', path: '/api/projects' },
    { name: 'Invoices list guard', path: '/api/invoices' },
    { name: 'Payments list guard', path: '/api/payments' },
    { name: 'Summary guard', path: '/api/summary' },
    { name: 'Server status guard', path: '/api/server/status' },
    { name: 'Monitors guard', path: '/api/monitors' },
  ];

  for (const ep of protectedEndpoints) {
    const res = await client.get(ep.name, ep.path, { sendCookie: false });
    assertEqual(res.status, 401, `${ep.name} should return 401`);
    assertEqual(res.data?.error, 'login required', `${ep.name} error message`);
  }

  // 2. /api/auth/me without session: contract specifies 401 with empty body
  console.log('-> [1.2] Testing /api/auth/me unauthenticated contract (empty 401)...');
  const meUnauth = await client.get('Auth me unauthenticated', '/api/auth/me', { sendCookie: false });
  assertEqual(meUnauth.status, 401, '/api/auth/me should return 401');
  assertEqual(meUnauth.rawText, '', '/api/auth/me body should be empty on 401');

  // 3. Bootstrap check & execution
  console.log('-> [1.3] Checking bootstrap state...');
  const bootstrapStatus = await client.get<{ needed: boolean }>('Bootstrap status check', '/api/auth/bootstrap', { sendCookie: false });
  assertEqual(bootstrapStatus.status, 200, 'Bootstrap status should return 200');

  if (bootstrapStatus.data.needed) {
    console.log('   Bootstrap needed: initializing owner account...');
    const bootstrapRes = await client.post('Perform bootstrap', '/api/auth/bootstrap', {
      username: TEST_AUTH.username,
      displayName: TEST_AUTH.displayName,
      email: TEST_AUTH.email,
      password: TEST_AUTH.password,
    }, { sendCookie: false });

    assertEqual(bootstrapRes.status, 200, 'Bootstrap should succeed with 200');
    assertEqual(bootstrapRes.data.username, TEST_AUTH.username, 'Bootstrapped username');
    assertEqual(bootstrapRes.data.role, 'owner', 'Bootstrapped role');
  } else {
    console.log('   Bootstrap already completed in DB.');
  }

  // Attempt duplicate bootstrap -> 409 Conflict
  console.log('-> [1.4] Testing duplicate bootstrap guard (409 Conflict)...');
  const dupBootstrap = await client.post('Duplicate bootstrap', '/api/auth/bootstrap', {
    username: 'another_user',
    displayName: 'Another',
    email: 'another@fond.local',
    password: 'another-user-secret',
  }, { sendCookie: false });
  assertEqual(dupBootstrap.status, 409, 'Duplicate bootstrap must return 409');
  assertEqual(dupBootstrap.data?.error, 'bootstrap already completed', 'Duplicate bootstrap error message');

  // 4. Invalid login rejection
  console.log('-> [1.5] Testing login with blank credentials (400 Bad Request)...');
  const blankLogin = await client.post('Login with empty body', '/api/auth/login', {}, { sendCookie: false });
  assertEqual(blankLogin.status, 400, 'Blank login should return 400');

  console.log('-> [1.6] Testing login with wrong credentials (401 Unauthorized)...');
  const wrongLogin = await client.post('Login with wrong password', '/api/auth/login', {
    username: TEST_AUTH.username,
    password: 'wrong_password_here',
  }, { sendCookie: false });
  assertEqual(wrongLogin.status, 401, 'Wrong password must return 401');
  assertEqual(wrongLogin.data?.error, 'invalid credentials', 'Wrong password error message');

  // 5. Valid login & session cookie management
  console.log('-> [1.7] Testing valid login and session cookie capture...');
  const validLogin = await client.post('Login valid credentials', '/api/auth/login', {
    username: TEST_AUTH.username,
    password: TEST_AUTH.password,
  });
  assertEqual(validLogin.status, 200, 'Login should succeed with 200');
  assertEqual(validLogin.data.username, TEST_AUTH.username, 'Logged in username');
  assertEqual(validLogin.data.displayName, TEST_AUTH.displayName, 'Logged in display name');
  assertEqual(validLogin.data.role, 'owner', 'Logged in role');

  const sessionCookie = client.getCookie('fond_session');
  assert(!!sessionCookie && sessionCookie.length > 10, 'fond_session cookie must be captured');
  console.log(`   Session cookie captured: ${sessionCookie.substring(0, 8)}...`);

  // 6. Accessing protected resources with valid session
  console.log('-> [1.8] Verifying session access on /api/auth/me and protected endpoints...');
  const meAuth = await client.get('Auth me with session', '/api/auth/me');
  assertEqual(meAuth.status, 200, '/api/auth/me should return 200');
  assertEqual(meAuth.data.username, TEST_AUTH.username, 'Auth me matches username');

  const clientsRes = await client.get('Clients list with session', '/api/clients');
  assertEqual(clientsRes.status, 200, 'Protected /api/clients should return 200');

  const summaryRes = await client.get('Summary with session', '/api/summary');
  assertEqual(summaryRes.status, 200, 'Protected /api/summary should return 200');

  // 7. Logout & session invalidation
  console.log('-> [1.9] Testing logout and server-side session invalidation...');
  const savedToken = sessionCookie;
  const logoutRes = await client.post('Logout request', '/api/auth/logout');
  assertEqual(logoutRes.status, 200, 'Logout should return 200');
  assertEqual(logoutRes.data?.ok, true, 'Logout response ok: true');

  // The client cookie jar should be cleared or set to empty
  const cookieAfterLogout = client.getCookie('fond_session');
  assert(!cookieAfterLogout, 'fond_session cookie should be removed from client jar');

  // 8. Security verification: Replay revoked session token -> MUST be rejected 401
  console.log('-> [1.10] Verifying revoked session token replay is rejected...');
  client.setCookie('fond_session', savedToken);
  const replayRes = await client.get('Replay revoked session on /api/auth/me', '/api/auth/me');
  assertEqual(replayRes.status, 401, 'Replaying invalidated session must return 401');

  // Re-login to keep authenticated session for subsequent flows
  console.log('-> [1.11] Re-authenticating for subsequent test flows...');
  client.clearCookies();
  const reLogin = await client.post('Re-login for next journeys', '/api/auth/login', {
    username: TEST_AUTH.username,
    password: TEST_AUTH.password,
  });
  assertEqual(reLogin.status, 200, 'Re-login should succeed');
  assert(!!client.getCookie('fond_session'), 'Session cookie active for subsequent journeys');

  console.log('✓ Flow 1 (Auth Lifecycle) passed 100%!\n');
}
