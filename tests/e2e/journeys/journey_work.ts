import { TestHttpClient } from '../lib/client.ts';
import { assert, assertEqual, assertContains } from '../lib/assertions.ts';

export interface WorkContext {
  client1Id: number;
  client2Id: number;
  project1Id: number;
  project2Id: number;
}

export async function runJourneyWork(client: TestHttpClient): Promise<WorkContext> {
  console.log('\n======================================================');
  console.log('  FLOW 2: WORK MANAGEMENT (JOURNEY B)');
  console.log('======================================================');

  // 1. Client Creation & Validation
  console.log('-> [2.1] Testing client validation (blank name -> 400)...');
  const badClient = await client.post('Create client blank name', '/api/clients', {
    name: '   ',
    email: 'bad@example.com',
  });
  assertEqual(badClient.status, 400, 'Blank name should fail with 400');
  assertContains(badClient.data?.error || badClient.rawText, 'name: must not be blank');

  console.log('-> [2.2] Creating Client 1 (IDR) and Client 2 (USD)...');
  const client1Res = await client.post('Create client 1 (IDR)', '/api/clients', {
    name: 'PT Nusantara Media Prima',
    email: 'finance@nusantara.test',
    phone: '+62811223344',
    address: 'Jl. Jenderal Sudirman Kav 25, Jakarta Selatan',
    taxId: '01.345.678.9-012.000',
    defaultCurrency: 'IDR',
    notes: 'Strategic local client',
  });
  assertEqual(client1Res.status, 201, 'Client 1 creation status');
  const client1Id = client1Res.data.id;
  assert(typeof client1Id === 'number' && client1Id > 0, 'Client 1 should have valid ID');
  assertEqual(client1Res.data.name, 'PT Nusantara Media Prima');
  assertEqual(client1Res.data.defaultCurrency, 'IDR');

  const client2Res = await client.post('Create client 2 (USD)', '/api/clients', {
    name: 'Global Tech Ventures LLC',
    email: 'billing@globaltech.test',
    phone: '+1-415-555-0199',
    address: '500 Howard St, San Francisco, CA 94105',
    taxId: 'US-94-1234567',
    defaultCurrency: 'USD',
    notes: 'Silicon Valley client',
  });
  assertEqual(client2Res.status, 201, 'Client 2 creation status');
  const client2Id = client2Res.data.id;
  assert(typeof client2Id === 'number' && client2Id > 0, 'Client 2 should have valid ID');
  assertEqual(client2Res.data.defaultCurrency, 'USD');

  // 2. Project Creation & Foreign Key Validation
  console.log('-> [2.3] Testing project validation on non-existent client (400)...');
  const badProject = await client.post('Create project non-existent client', '/api/projects', {
    clientId: 9999999,
    name: 'Orphan Project',
    status: 'active',
  });
  assertEqual(badProject.status, 400, 'Project for invalid client must return 400');
  assertContains(badProject.data?.error || badProject.rawText, 'client not found');

  console.log('-> [2.4] Creating projects linked to clients...');
  const project1Res = await client.post('Create project 1 for Client 1', '/api/projects', {
    clientId: client1Id,
    name: 'Core Infrastructure Migration',
    status: 'active',
    price: 15000000.0,
    hours: 80.0,
    currency: 'IDR',
    startedAt: '2026-10-01',
    endedAt: null,
  });
  assertEqual(project1Res.status, 201, 'Project 1 creation status');
  const project1Id = project1Res.data.id;
  assertEqual(project1Res.data.clientId, client1Id, 'Project 1 clientId');
  assertEqual(project1Res.data.clientName, 'PT Nusantara Media Prima', 'Project 1 clientName joined');
  assertEqual(project1Res.data.status, 'active', 'Project 1 status');

  const project2Res = await client.post('Create project 2 for Client 2', '/api/projects', {
    clientId: client2Id,
    name: 'Cross-Border Settlement API',
    status: 'active',
    price: 5000.0,
    hours: 25.0,
    currency: 'USD',
    startedAt: '2026-10-05',
    endedAt: null,
  });
  assertEqual(project2Res.status, 201, 'Project 2 creation status');
  const project2Id = project2Res.data.id;
  assertEqual(project2Res.data.clientId, client2Id, 'Project 2 clientId');
  assertEqual(project2Res.data.clientName, 'Global Tech Ventures LLC', 'Project 2 clientName joined');

  // 3. Listing & Client Filter Verification
  console.log('-> [2.5] Testing project listing and filtering by clientId...');
  const allProjects = await client.get('List all projects', '/api/projects');
  assertEqual(allProjects.status, 200, 'Projects list status');
  const hasProj1 = allProjects.data.some((p: any) => p.id === project1Id);
  const hasProj2 = allProjects.data.some((p: any) => p.id === project2Id);
  assert(hasProj1 && hasProj2, 'All projects list should contain both created projects');

  const filteredClient1 = await client.get(
    'List projects filtered by Client 1',
    `/api/projects?clientId=${client1Id}`
  );
  assertEqual(filteredClient1.status, 200, 'Filtered projects status');
  assert(
    filteredClient1.data.every((p: any) => p.clientId === client1Id),
    'Filtered list should strictly match client 1'
  );
  assert(
    filteredClient1.data.some((p: any) => p.id === project1Id),
    'Filtered list contains project 1'
  );

  // 4. Summary Relation Verification
  console.log('-> [2.6] Verifying data relations in /api/summary...');
  const summaryRes = await client.get('Get overview summary', '/api/summary');
  assertEqual(summaryRes.status, 200, 'Summary status');
  assert(summaryRes.data.clients >= 2, 'Summary clients count >= 2');
  assert(summaryRes.data.projects >= 2, 'Summary projects count >= 2');
  const activeProjNames = (summaryRes.data.activeProjects || []).map((p: any) => p.name);
  assert(
    activeProjNames.includes('Core Infrastructure Migration'),
    'activeProjects in summary includes project 1'
  );

  // 5. Updating Work Data
  console.log('-> [2.7] Updating Client 1 and Project 1 details...');
  const updateClientRes = await client.put('Update Client 1', `/api/clients/${client1Id}`, {
    name: 'PT Nusantara Media Prima (Tbk)',
    email: 'finance-corp@nusantara.test',
    phone: '+62811999988',
    address: 'Jl. Jenderal Sudirman Kav 25, Menara Satu Lt. 12, Jakarta',
    taxId: '01.345.678.9-012.000',
    defaultCurrency: 'IDR',
    notes: 'Client upgraded to public listed tier',
  });
  assertEqual(updateClientRes.status, 200, 'Update client status');
  assertEqual(updateClientRes.data.name, 'PT Nusantara Media Prima (Tbk)');

  const updateProjRes = await client.put('Update Project 1', `/api/projects/${project1Id}`, {
    clientId: client1Id,
    name: 'Core Infrastructure Migration (Phase 2)',
    status: 'paused',
    price: 18500000.0,
    hours: 95.5,
    currency: 'IDR',
    startedAt: '2026-10-01',
    endedAt: '2026-12-31',
  });
  assertEqual(updateProjRes.status, 200, 'Update project status');
  assertEqual(updateProjRes.data.status, 'paused', 'Updated status is paused');
  assertEqual(updateProjRes.data.name, 'Core Infrastructure Migration (Phase 2)');

  // 6. Referential Integrity Edge Case: Trying to delete Client 1 while Project 1 references it
  console.log('-> [2.8] Testing FK constraint: Delete client with active project (409 Conflict)...');
  const conflictDelete = await client.delete(
    'Delete client with existing project',
    `/api/clients/${client1Id}`
  );
  assertEqual(conflictDelete.status, 409, 'Deleting client with projects must return 409 Conflict');
  assertContains(
    conflictDelete.data?.error || conflictDelete.rawText,
    'client is still in use (e.g. a project)'
  );

  // 7. Cleanup Project 1 and Client 1
  console.log('-> [2.9] Cleanly deleting Project 1, then Client 1...');
  const delProj1 = await client.delete('Delete Project 1', `/api/projects/${project1Id}`);
  assertEqual(delProj1.status, 204, 'Delete project should return 204 No Content');

  const getDeletedProj = await client.get('Verify Project 1 deleted', `/api/projects/${project1Id}`);
  assertEqual(getDeletedProj.status, 404, 'Deleted project should return 404');

  const delClient1 = await client.delete('Delete Client 1', `/api/clients/${client1Id}`);
  assertEqual(delClient1.status, 204, 'Delete client after project removal should return 204 No Content');

  const getDeletedClient = await client.get('Verify Client 1 deleted', `/api/clients/${client1Id}`);
  assertEqual(getDeletedClient.status, 404, 'Deleted client should return 404');

  console.log('✓ Flow 2 (Work Management) passed 100%!\n');

  return {
    client1Id,
    client2Id,
    project1Id,
    project2Id,
  };
}
