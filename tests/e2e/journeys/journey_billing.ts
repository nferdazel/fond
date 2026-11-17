import { TestHttpClient } from '../lib/client.ts';
import { assert, assertEqual, assertCloseTo, assertContains } from '../lib/assertions.ts';

export async function runJourneyBilling(client: TestHttpClient): Promise<void> {
  console.log('\n======================================================');
  console.log('  FLOW 3: BILLING & INVOICE (JOURNEY C)');
  console.log('======================================================');

  // 1. Setup client & project for invoice
  console.log('-> [3.1] Setting up client and project for billing...');
  const clientRes = await client.post('Billing setup client', '/api/clients', {
    name: 'Atlas Cloud Dynamics',
    email: 'finance@atlascloud.test',
    phone: '+6281355556666',
    address: 'One Pacific Place, SCBD Jakarta',
    taxId: '02.456.789.0-123.000',
    defaultCurrency: 'IDR',
  });
  assertEqual(clientRes.status, 201, 'Billing client created');
  const clientId = clientRes.data.id;

  const projectRes = await client.post('Billing setup project', '/api/projects', {
    clientId,
    name: 'Atlas Multi-Region Kubernetes Deployment',
    status: 'active',
    price: 45000000.0,
    hours: 120.0,
    currency: 'IDR',
    startedAt: '2026-10-01',
  });
  assertEqual(projectRes.status, 201, 'Billing project created');
  const projectId = projectRes.data.id;

  // 2. Invoice validation edge cases
  console.log('-> [3.2] Testing invoice validation (zero items, negative price, bad tax)...');
  const zeroItems = await client.post('Invoice with zero items', '/api/invoices', {
    clientId,
    currency: 'IDR',
    dueDays: 14,
    taxRate: 0.11,
    items: [],
  });
  assertEqual(zeroItems.status, 400, 'Zero items must return 400');
  assertContains(zeroItems.data?.error || zeroItems.rawText, 'invoice must have at least one item');

  const negPrice = await client.post('Invoice negative unitPrice', '/api/invoices', {
    clientId,
    currency: 'IDR',
    dueDays: 14,
    taxRate: 0.11,
    items: [{ description: 'Invalid item', quantity: 1, unitPrice: -500.0 }],
  });
  assertEqual(negPrice.status, 400, 'Negative price must return 400');
  assertContains(negPrice.data?.error || negPrice.rawText, 'unitPrice: must be greater than or equal to 0');

  const badTax = await client.post('Invoice invalid tax rate (>100%)', '/api/invoices', {
    clientId,
    currency: 'IDR',
    dueDays: 14,
    taxRate: 1.5,
    items: [{ description: 'Item', quantity: 1, unitPrice: 1000.0 }],
  });
  assertEqual(badTax.status, 400, 'Unreasonable tax rate must return 400');
  assertContains(badTax.data?.error || badTax.rawText, 'unreasonable tax rate');

  // 3. Create Invoice with multiple line items & verify financial calculations
  console.log('-> [3.3] Creating invoice with 3 line items and verifying financial calculations...');
  const createInvRes = await client.post('Create invoice with line items', '/api/invoices', {
    clientId,
    projectId,
    currency: 'IDR',
    exchangeRate: 1.0,
    issuedAt: '2026-10-10',
    dueDays: 14,
    taxRate: 0.11,
    notes: 'Payment terms: Bank Transfer within 14 days.',
    items: [
      {
        description: 'Kubernetes Cluster Architecture & Setup',
        quantity: 2,
        unitPrice: 15000000.0, // line total: 30,000,000
      },
      {
        description: 'CI/CD Pipeline Automation',
        quantity: 1,
        unitPrice: 10000000.0, // line total: 10,000,000
      },
      {
        description: 'SRE Runbooks & Observability',
        quantity: 5,
        unitPrice: 1000000.0, // line total: 5,000,000
      },
    ],
  });
  assertEqual(createInvRes.status, 201, 'Invoice creation status');
  const invoice = createInvRes.data;
  const invoiceId = invoice.id;
  assert(typeof invoiceId === 'number' && invoiceId > 0, 'Valid invoice ID');
  assertEqual(invoice.clientId, clientId, 'Invoice linked to client');
  assertEqual(invoice.projectId, projectId, 'Invoice linked to project');
  assertEqual(invoice.status, 'draft', 'Initial status is draft');
  assert(invoice.number.startsWith('INV-2026-'), `Invoice number pattern: ${invoice.number}`);

  // Calculations verification:
  // Subtotal = 30M + 10M + 5M = 45,000,000.00
  // TaxAmount = 45M * 0.11 = 4,950,000.00
  // Total = 45M + 4.95M = 49,950,000.00
  console.log(`   Verifying Subtotal: ${invoice.subtotal}, Tax: ${invoice.taxAmount}, Total: ${invoice.total}`);
  assertCloseTo(Number(invoice.subtotal), 45000000.0, 0.01, 'Subtotal calculation');
  assertCloseTo(Number(invoice.taxAmount), 4950000.0, 0.01, 'Tax calculation (11%)');
  assertCloseTo(Number(invoice.total), 49950000.0, 0.01, 'Total calculation');
  assertEqual(invoice.items.length, 3, 'Invoice has 3 line items');
  assertEqual(Number(invoice.items[0].amount), 30000000.0, 'Item 0 line amount');
  assertEqual(Number(invoice.items[1].amount), 10000000.0, 'Item 1 line amount');
  assertEqual(Number(invoice.items[2].amount), 5000000.0, 'Item 2 line amount');

  // 4. Status Transition
  console.log('-> [3.4] Testing invoice status transition: draft -> sent...');
  const patchInvalid = await client.patch('Patch invalid invoice status', `/api/invoices/${invoiceId}/status`, {
    status: 'invalid_status_xyz',
  });
  assertEqual(patchInvalid.status, 400, 'Invalid status patch should return 400');

  const patchSent = await client.patch('Patch invoice status to sent', `/api/invoices/${invoiceId}/status`, {
    status: 'sent',
  });
  assertEqual(patchSent.status, 200, 'Patch to sent status');
  assertEqual(patchSent.data.status, 'sent', 'Status successfully changed to sent');

  // 5. PDF Generation & Binary Verification
  console.log('-> [3.5] Generating PDF invoice and validating binary headers & magic bytes...');
  const pdfRes = await client.getBinary('Generate Invoice PDF (ID)', `/api/invoices/${invoiceId}/pdf`);
  assertEqual(pdfRes.status, 200, 'PDF response status');
  assertEqual(pdfRes.contentType, 'application/pdf', 'PDF Content-Type');
  const disposition = pdfRes.headers.get('content-disposition') || '';
  assert(disposition.includes('inline'), `Content-Disposition includes inline: ${disposition}`);
  assert(disposition.includes(`${invoice.number}.pdf`), `Content-Disposition filename: ${disposition}`);

  // Magic bytes: %PDF- (hex: 25 50 44 46 2d)
  const magic = pdfRes.buffer.subarray(0, 5).toString('ascii');
  assertEqual(magic, '%PDF-', 'PDF magic bytes (%PDF-)');
  assert(pdfRes.buffer.length > 500, `PDF buffer length: ${pdfRes.buffer.length} bytes`);
  console.log(`   Generated valid PDF: ${pdfRes.buffer.length} bytes, magic: ${magic}`);

  // English PDF
  const pdfEn = await client.getBinary('Generate Invoice PDF (EN)', `/api/invoices/${invoiceId}/pdf?lang=en`);
  assertEqual(pdfEn.status, 200, 'English PDF status');
  assertEqual(pdfEn.buffer.subarray(0, 5).toString('ascii'), '%PDF-', 'English PDF magic bytes');

  // 6. Payment Registration & Automatic Status Settlement
  console.log('-> [3.6] Testing payment registration and auto-settlement to PAID...');
  // Partial Payment: 25,000,000.00 IDR
  const partialPay = await client.post('Register partial payment 1', '/api/payments', {
    invoiceId,
    paidAt: '2026-10-15',
    amount: 25000000.0,
    currency: 'IDR',
    exchangeRate: 1.0,
    method: 'bank_transfer',
    note: 'DP 50% Milestone 1',
  });
  assertEqual(partialPay.status, 201, 'Partial payment created');
  const payment1Id = partialPay.data.id;
  assertEqual(Number(partialPay.data.amountIdr), 25000000.0, 'Amount IDR recorded');

  // Invoice should still be 'sent' (49.95M - 25M = 24.95M remaining)
  const invAfterPartial = await client.get('Get invoice after partial payment', `/api/invoices/${invoiceId}`);
  assertEqual(invAfterPartial.data.status, 'sent', 'Invoice status still sent after partial payment');

  // Settlement Payment: 24,950,000.00 IDR
  console.log('   Registering final settlement payment of 24,950,000.00 IDR...');
  const settlementPay = await client.post('Register final settlement payment', '/api/payments', {
    invoiceId,
    paidAt: '2026-10-16',
    amount: 24950000.0,
    currency: 'IDR',
    exchangeRate: 1.0,
    method: 'bank_transfer',
    note: 'Final settlement payment',
  });
  assertEqual(settlementPay.status, 201, 'Settlement payment created');
  const payment2Id = settlementPay.data.id;

  // Invoice status MUST NOW AUTOMATICALLY BE 'paid'
  const invAfterFull = await client.get('Get invoice after full payment', `/api/invoices/${invoiceId}`);
  assertEqual(invAfterFull.data.status, 'paid', 'Invoice status automatically transitioned to PAID!');
  console.log('   Invoice status successfully transitioned to: PAID');

  // 7. Verification in Overview Summary
  console.log('-> [3.7] Verifying settled income and invoice status in /api/summary...');
  const summaryRes = await client.get('Summary check after payment', '/api/summary');
  assertEqual(summaryRes.status, 200, 'Summary status');
  assert(summaryRes.data.invoicesPaid >= 1, 'invoicesPaid count reflects settled invoice');
  assert(summaryRes.data.incomeIdr >= 49950000.0, 'incomeIdr reflects received payment totals');

  // 8. Financial Integrity & Cascade Constraints
  console.log('-> [3.8] Testing financial deletion guard (cannot delete invoice with payments)...');
  const deleteBlocked = await client.delete('Delete invoice with payments', `/api/invoices/${invoiceId}`);
  assertEqual(deleteBlocked.status, 409, 'Deleting invoice with payments must fail 409 Conflict');
  assertContains(deleteBlocked.data?.error || deleteBlocked.rawText, 'invoice has payments; delete them first');

  // Delete payment 2 -> invoice should revert to 'sent'
  console.log('-> [3.9] Deleting payment 2: verifying invoice status reverts to sent...');
  const delPay2 = await client.delete('Delete payment 2', `/api/payments/${payment2Id}`);
  assertEqual(delPay2.status, 204, 'Payment 2 deleted');

  const invReverted = await client.get('Get invoice after removing payment 2', `/api/invoices/${invoiceId}`);
  assertEqual(invReverted.data.status, 'sent', 'Invoice status reverted back to sent after removing payment!');

  // Cleanup payment 1, then invoice, project, client
  console.log('-> [3.10] Cleaning up payment 1 and invoice...');
  const delPay1 = await client.delete('Delete payment 1', `/api/payments/${payment1Id}`);
  assertEqual(delPay1.status, 204, 'Payment 1 deleted');

  const delInv = await client.delete('Delete invoice without payments', `/api/invoices/${invoiceId}`);
  assertEqual(delInv.status, 204, 'Invoice deleted');

  const getDeletedInv = await client.get('Verify invoice deleted', `/api/invoices/${invoiceId}`);
  assertEqual(getDeletedInv.status, 404, 'Deleted invoice returns 404');

  await client.delete('Cleanup billing project', `/api/projects/${projectId}`);
  await client.delete('Cleanup billing client', `/api/clients/${clientId}`);

  console.log('✓ Flow 3 (Billing & Invoice) passed 100%!\n');
}
