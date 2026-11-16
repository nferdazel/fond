import { browser } from '$app/env';

export type Locale = 'en';

/** The old locale key; cleared on boot so a saved preference cannot come back. */
const KEY = 'fond.locale';

type Dict = Record<string, string>;

/** English catalog. The app ships exactly one. */
export const en: Dict = {
  'app.loading': 'Loading…',
  'nav.overview': 'Overview',
  'nav.clients': 'Clients',
  'nav.projects': 'Projects',
  'nav.invoices': 'Invoices',
  'nav.work': 'Work',
  'nav.billing': 'Billing',
  'nav.server': 'Server',
  'nav.skip': 'Skip to content',
  'nav.mainLabel': 'Main navigation',
  'nav.themeLight': 'Switch to light theme',
  'nav.themeDark': 'Switch to dark theme',
  'nav.theme': 'Theme',
  'nav.logout': 'Log out',
  'nav.account': 'Account',
  'nav.menu': 'Menu',
  'nav.language': 'Language',
  'nav.openMenu': 'Open menu',
  'nav.closeMenu': 'Close menu',

  'auth.login': 'Sign in',
  'auth.setup': 'Initial setup',
  'auth.username': 'Username',
  'auth.password': 'Password',
  'auth.displayName': 'Display name',
  'auth.emailOptional': 'Email (optional)',
  'auth.signIn': 'Sign in',
  'auth.createOwner': 'Create owner',
  'auth.processing': 'Working…',
  'auth.setupHint': 'No user yet. Create the first owner.',
  'auth.expired': 'Session ended. Please sign in again.',
  'auth.subtitle': 'Precision operations workspace for freelance delivery and server telemetry.',
  'auth.error': 'Something went wrong',
  'auth.onlyDoor': 'One door. No account, no signup.',

  'common.save': 'Save',
  'common.saving': 'Saving…',
  'common.cancel': 'Cancel',
  'common.delete': 'Delete',
  'common.edit': 'Edit',
  'common.more': 'More actions',
  'common.close': 'Close',
  'common.reload': 'Reload',
  'common.open': 'Open',
  'common.optional': 'optional',
  'common.scrollHint': 'Scroll sideways for the rest of the row',
  'common.empty': 'Nothing here yet.',
  'common.confirm': 'Confirm',
  'common.yes': 'Yes',
  'common.none': 'none',
  'common.created': 'Saved',
  'common.deleted': 'Deleted',
  'common.error': 'An error occurred',

  'clients.title': 'Clients',
  'clients.add': 'Add client',
  'clients.new': 'New client',
  'clients.edit': 'Edit client',
  'clients.name': 'Name',
  'clients.email': 'Email',
  'clients.phone': 'Phone',
  'clients.taxId': 'Tax ID',
  'clients.currency': 'Currency',
  'clients.address': 'Address',
  'clients.notes': 'Notes',
  'clients.empty': 'No clients yet.',
  'clients.deleteTitle': 'Delete client',
  'clients.deleteMessage': 'Delete client "{name}"?',

  'projects.title': 'Projects',
  'projects.add': 'Add project',
  'projects.new': 'New project',
  'projects.edit': 'Edit project',
  'projects.client': 'Client',
  'projects.name': 'Project name',
  'projects.status': 'Status',
  'projects.rate': 'Hourly rate',
  'projects.price': 'Project price',
  'projects.hours': 'Estimated hours',
  'projects.dates': 'Dates',
  'projects.rateDerived': 'calculated from price / hours',
  'projects.hourShort': 'h',
  'projects.currency': 'Currency',
  'projects.started': 'Start',
  'projects.ended': 'End',
  'projects.selectClient': 'Choose client…',
  'projects.selectStatus': 'Choose status…',
  'projects.empty': 'No projects yet.',
  'projects.needClient': 'Create a client first on the Clients page.',
  'projects.deleteTitle': 'Delete project',
  'projects.deleteMessage': 'Delete project "{name}"?',
  'status.active': 'Active',
  'status.paused': 'Paused',
  'status.done': 'Done',
  'status.inProgress': 'In progress',
  'status.completed': 'Completed',
  'status.planned': 'Planned',

  'invoices.title': 'Invoices',
  'invoices.overdue': 'Overdue',
  'invoices.tabInvoices': 'Invoices',
  'invoices.add': 'New invoice',
  'invoices.billFromTime': 'Bill from time',
  'invoices.number': 'Number',
  'invoices.client': 'Client',
  'invoices.project': 'Project',
  'invoices.noProject': 'No project',
  'invoices.status': 'Status',
  'invoices.total': 'Total',
  'invoices.currency': 'Currency',
  'invoices.rate': 'Rate to IDR',
  'invoices.issued': 'Issue date',
  'invoices.dueDays': 'Due',
  'invoices.terms': 'days',
  'invoices.items': 'Items',
  'invoices.itemDesc': 'Description',
  'invoices.qty': 'Qty',
  'invoices.unitPrice': 'Unit price',
  'invoices.tax': 'Tax',
  'invoices.taxHint': '0 for non-VAT, e.g. 0.11 for 11%',
  'invoices.notes': 'Notes',
  'invoices.subtotal': 'Subtotal',
  'invoices.grand': 'Total',
  'invoices.addItem': 'Add item',
  'invoices.removeItem': 'Remove item',
  'invoices.description': 'Description',
  'invoices.empty': 'No invoices yet.',
  'invoices.needClient': 'Create a client first on the Clients page.',
  'invoices.deleteTitle': 'Delete invoice',
  'invoices.deleteMessage': 'Delete invoice {number}?',
  'invoices.send': 'Send',
  'invoices.pay': 'Pay',
  'invoices.pdf': 'PDF',
  'invstatus.draft': 'Draft',
  'invstatus.sent': 'Sent',
  'invstatus.paid': 'Paid',
  'invstatus.void': 'Void',
  'billing.new': 'New invoice',
  'billing.edit': 'Edit',
  'billing.paymentTitle': 'Payment {number}',
  'billing.paidAt': 'Payment date',
  'billing.amount': 'Amount',
  'billing.method': 'Method',
  'billing.note': 'Note',
  'billing.savePayment': 'Save payment',
  'billing.methodPlaceholder': 'Transfer, cash, ...',
  'billing.billTitle': 'Bill from time',
  'billing.selectClient': 'Choose client…',
  'billing.noBillable': 'No billable time for this client.',
  'billing.charge': 'Bill',
  'billing.income': 'Income (IDR)',

  'overview.title': 'Overview',
  'work.title': 'Work',
  'work.all': 'All',
  'work.confirmDelete': 'Delete "{name}"?',

  'billing.title': 'Billing',

  'overview.clients': 'Clients',
  'overview.projects': 'Projects',
  'overview.income': 'Income',
  'overview.openInvoices': 'Open invoices',
  'overview.activeProjects': 'Active projects',
  'overview.invoicesPaid': 'Invoices Paid',
  'overview.unavailable': 'Summary unavailable.',
  'overview.retry': 'Retry',
  'overview.pipeline': 'Operations & Cashflow Pipeline',
  'overview.outstanding': 'Outstanding Receivables',
  'overview.incomeVelocity': 'Income Velocity',
  'overview.stageClients': 'Clients',
  'overview.stageProjects': 'Projects',
  'overview.stageInvoices': 'Invoiced',
  'overview.stageSettled': 'Settled',
  'overview.recentLedger': 'Open Invoices Ledger',
  'overview.noActiveProjects': 'No active projects currently in flight.',
  'overview.noOpenInvoices': 'No open invoices awaiting payment.',
  'overview.rateEffective': 'eff. rate',
  'overview.viewAll': 'View all',
  'work.clientSwitcher': 'Client selection',
  'work.clientProjects': '{count} projects',
  'work.clientProjectOne': '1 project',
  'work.effectiveRate': 'Rate',
  'work.timeline': 'Timeline',
  'invoices.lineItems': 'Line items',
  'invoices.lineTotal': 'Line total',
  'invoices.formTitle': 'Invoice details',
  'invoices.summaryTitle': 'Summary calculation',

  'server.title': 'Server',
  'server.servicesUp': '{up} of {total} services up',
  'server.monitorsTitle': 'Monitors',
  'server.filterAll': 'All',
  'server.filterApi': 'API',
  'server.filterWeb': 'Web',
  'server.filterInfra': 'Infrastructure',
  'server.secApi': 'Backend (API)',
  'server.secWeb': 'Frontend (Web)',
  'server.secInfra': 'Infrastructure',
  'server.pending': 'Pending',
  'server.uptime24hTitle': 'Uptime, last 24 hours',
  'server.incidentsTitle': 'Recent incidents',
  'server.ongoing': 'ongoing',
  'server.copyToken': 'Copy push token',

  'server.mapTitle': 'Topology',
  'server.topologyEdge': 'Edge',
  'server.topologyServices': 'Services',
  'server.topologyStorage': 'Storage',
  'server.topologyGateway': 'Gateway',
  'server.topologyDb': 'Postgres',
  'server.topologyBackup': 'Backup',
  'server.endpoint': 'Endpoint',
  'server.engine': 'Engine',
  'server.port': 'Port',
  'server.backupState': 'Backup',
  'server.host': 'Host',
  'server.load': 'Load 1 min',
  'server.memory': 'Memory available',
  'server.disk': 'Disk used',
  'server.of': 'of',
  'server.free': 'free',
  'server.flowTitle': 'Workflow',
  'server.layersTitle': 'Services',
  'server.name': 'Name',
  'server.status': 'Status',
  'server.http': 'HTTP',
  'server.time': 'Time',
  'server.up': 'Up',
  'server.down': 'Down',
  'server.live': 'Live',
  'server.disconnected': 'Disconnected',
  'server.updated': 'updated',
  'server.logsTitle': 'Deploy logs',
  'server.logTitle': 'Deploy log: {project}',
  'server.logError': 'Could not load log',
  'server.logEmpty': '(empty)',
  'server.emptyServices': 'No service targets.',
  'server.noData': 'No data',
  'server.category': 'Category',

  'error.docTitle': 'Error · fond',
  'error.title': 'Something went wrong',
  'error.body': 'The page could not be shown.',
  'error.backHome': 'Back to overview',
  'scene.map': 'Server topology',
  'scene.nodeTelemetry': 'Node telemetry',

  'overview.kpiLabel': 'Key performance indicators',
  'server.telemetryRegion': 'Operational telemetry status',
  'invoices.ledgerTotal': 'Ledger total',
  'invoices.loadFailed': 'Invoices could not be loaded.',
  'invoices.paymentsFailed': 'Payment history could not be loaded.',
  'work.clientsFailed': 'Clients could not be loaded.',
  'work.projectsFailed': 'Projects could not be loaded.',
  'error.notFoundTitle': 'Page not found',
  'error.notFoundBody': 'That address does not exist in this app.',
  'nav.pages': 'Pages'
};
/**
 * Lightweight runes-based i18n. One catalog, English.
 * `t(key, params)` substitutes {placeholders}.
 */
class I18nStore {
  locale = $state<Locale>('en');

  init() {
    if (!browser) return;
    localStorage.removeItem(KEY);
    document.documentElement.lang = 'en';
  }

  /** Translate a key; an unknown key renders as itself. */
  t(key: string, params?: Record<string, string | number>): string {
    let text = en[key] ?? key;
    if (params) {
      for (const [k, v] of Object.entries(params)) {
        text = text.replaceAll(`{${k}}`, String(v));
      }
    }
    return text;
  }

  /** Locale tag for Intl (numbers and dates). */
  intlLocale(): string {
    return 'en-US';
  }
}

export const i18n = new I18nStore();

/** Shorthand: `t('key')` inside components. */
export function t(key: string, params?: Record<string, string | number>): string {
  return i18n.t(key, params);
}
