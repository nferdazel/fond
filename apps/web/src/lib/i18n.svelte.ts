import { browser } from '$app/environment';

export type Locale = 'en' | 'id';

const KEY = 'fond.locale';
export const SUPPORTED: Locale[] = ['en', 'id'];

type Dict = Record<string, string>;

/** Katalog English (default). Sumber kebenaran kunci. */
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
  'auth.error': 'Something went wrong',

  'common.save': 'Save',
  'common.saving': 'Saving…',
  'common.cancel': 'Cancel',
  'common.delete': 'Delete',
  'common.edit': 'Edit',
  'common.close': 'Close',
  'common.reload': 'Reload',
  'common.open': 'Open',
  'common.optional': 'optional',
  'common.empty': 'Nothing here yet.',
  'common.confirm': 'Confirm',
  'common.yes': 'Yes',
  'common.none': 'none',
  'common.created': 'Saved',
  'common.deleted': 'Deleted',
  'common.error': 'An error occurred',

  'clients.title': 'Clients',
  'clients.eyebrow': 'Work',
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
  'projects.eyebrow': 'Work',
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

  'invoices.title': 'Invoices',
  'invoices.overdue': 'Overdue',
  'invoices.eyebrow': 'Billing',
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
  'overview.eyebrow': 'Workspace',
  'work.title': 'Work',
  'work.all': 'All',
  'work.eyebrow': 'Delivery',
  'work.confirmDelete': 'Delete "{name}"?',

  'billing.title': 'Billing',
  'billing.eyebrow': 'Billing',

  'overview.clients': 'Clients',
  'overview.projects': 'Projects',
  'overview.income': 'Income',
  'overview.openInvoices': 'Open invoices',
  'overview.activeProjects': 'Active projects',
  'overview.invoicesPaid': 'Paid',
  'overview.unavailable': 'Summary unavailable.',

  'server.eyebrow': 'Infrastructure',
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

  'server.mapTitle': 'Operations map',
  'server.legendActivity': 'Blinking = activity',
  'server.mapHint':
    'Each sphere is a service, live from server data. Packets move on health checks; the core pulses with load.',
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

  'cms.title': 'Blog',
  'cms.lead': 'The blog page is not built yet.',
  'cms.body':
    'Planned: manage articles (markdown) published to qouver.com via commit, keeping the site static. Nothing to show here yet.',

  'error.docTitle': 'Error · fond',
  'error.title': 'Something went wrong',
  'error.body': 'The page could not be shown.',
  'error.backHome': 'Back to overview',
  'scene.error': '3D failed to load'
};

/** Katalog Indonesia. */
export const id: Dict = {
  'app.loading': 'Memuat…',
  'nav.overview': 'Ringkasan',
  'nav.clients': 'Klien',
  'nav.projects': 'Project',
  'nav.invoices': 'Invoice',
  'nav.work': 'Kerja',
  'nav.billing': 'Tagihan',
  'nav.server': 'Server',
  'nav.skip': 'Lompat ke konten',
  'nav.mainLabel': 'Navigasi utama',
  'nav.themeLight': 'Ganti ke tema terang',
  'nav.themeDark': 'Ganti ke tema gelap',
  'nav.theme': 'Tema',
  'nav.logout': 'Keluar',

  'auth.login': 'Masuk',
  'auth.setup': 'Setup awal',
  'auth.username': 'Username',
  'auth.password': 'Password',
  'auth.displayName': 'Nama tampilan',
  'auth.emailOptional': 'Email (opsional)',
  'auth.signIn': 'Masuk',
  'auth.createOwner': 'Buat owner',
  'auth.processing': 'Memproses…',
  'auth.setupHint': 'Belum ada pengguna. Buat owner pertama.',
  'auth.expired': 'Sesi berakhir. Silakan masuk lagi.',
  'auth.error': 'Terjadi kesalahan',

  'common.save': 'Simpan',
  'common.saving': 'Menyimpan…',
  'common.cancel': 'Batal',
  'common.delete': 'Hapus',
  'common.edit': 'Ubah',
  'common.close': 'Tutup',
  'common.reload': 'Muat ulang',
  'common.open': 'Buka',
  'common.optional': 'opsional',
  'common.empty': 'Belum ada data.',
  'common.confirm': 'Konfirmasi',
  'common.yes': 'Ya',
  'common.none': 'tidak ada',
  'common.created': 'Tersimpan',
  'common.deleted': 'Terhapus',
  'common.error': 'Terjadi kesalahan',

  'clients.title': 'Klien',
  'clients.eyebrow': 'Kerja',
  'clients.add': 'Tambah klien',
  'clients.new': 'Klien baru',
  'clients.edit': 'Ubah klien',
  'clients.name': 'Nama',
  'clients.email': 'Email',
  'clients.phone': 'Telepon',
  'clients.taxId': 'NPWP',
  'clients.currency': 'Mata uang',
  'clients.address': 'Alamat',
  'clients.notes': 'Catatan',
  'clients.empty': 'Belum ada klien.',
  'clients.deleteTitle': 'Hapus klien',
  'clients.deleteMessage': 'Hapus klien "{name}"?',

  'projects.title': 'Project',
  'projects.eyebrow': 'Kerja',
  'projects.add': 'Tambah project',
  'projects.new': 'Project baru',
  'projects.edit': 'Ubah project',
  'projects.client': 'Klien',
  'projects.name': 'Nama project',
  'projects.status': 'Status',
  'projects.rate': 'Tarif per jam',
  'projects.price': 'Harga project',
  'projects.hours': 'Perkiraan jam',
  'projects.dates': 'Tanggal',
  'projects.rateDerived': 'dihitung dari harga / jam',
  'projects.hourShort': 'jam',
  'projects.currency': 'Mata uang',
  'projects.started': 'Mulai',
  'projects.ended': 'Selesai',
  'projects.selectClient': 'Pilih klien…',
  'projects.selectStatus': 'Pilih status…',
  'projects.empty': 'Belum ada project.',
  'projects.needClient': 'Buat klien dulu di halaman Klien.',
  'projects.deleteTitle': 'Hapus project',
  'projects.deleteMessage': 'Hapus project "{name}"?',
  'status.active': 'Aktif',
  'status.paused': 'Jeda',
  'status.done': 'Selesai',

  'invoices.title': 'Invoice',
  'invoices.overdue': 'Jatuh tempo',
  'invoices.eyebrow': 'Tagihan',
  'invoices.tabInvoices': 'Invoice',
  'invoices.add': 'Buat invoice',
  'invoices.billFromTime': 'Tagih dari waktu',
  'invoices.number': 'Nomor',
  'invoices.client': 'Klien',
  'invoices.project': 'Project',
  'invoices.noProject': 'Tanpa project',
  'invoices.status': 'Status',
  'invoices.total': 'Total',
  'invoices.currency': 'Mata uang',
  'invoices.rate': 'Kurs ke IDR',
  'invoices.issued': 'Tanggal terbit',
  'invoices.dueDays': 'Jatuh tempo',
  'invoices.terms': 'hari',
  'invoices.items': 'Item',
  'invoices.itemDesc': 'Deskripsi',
  'invoices.qty': 'Jumlah',
  'invoices.unitPrice': 'Harga satuan',
  'invoices.tax': 'Pajak',
  'invoices.taxHint': '0 untuk non-PKP, mis. 0.11 untuk 11%',
  'invoices.notes': 'Catatan',
  'invoices.subtotal': 'Subtotal',
  'invoices.grand': 'Total',
  'invoices.addItem': 'Tambah item',
  'invoices.removeItem': 'Hapus item',
  'invoices.description': 'Deskripsi',
  'invoices.empty': 'Belum ada invoice.',
  'invoices.needClient': 'Buat klien dulu di halaman Klien.',
  'invoices.deleteTitle': 'Hapus invoice',
  'invoices.deleteMessage': 'Hapus invoice {number}?',
  'invoices.send': 'Kirim',
  'invoices.pay': 'Bayar',
  'invoices.pdf': 'PDF',
  'invstatus.draft': 'Draf',
  'invstatus.sent': 'Terkirim',
  'invstatus.paid': 'Dibayar',
  'invstatus.void': 'Batal',
  'billing.new': 'Invoice baru',
  'billing.edit': 'Ubah',
  'billing.paymentTitle': 'Pembayaran {number}',
  'billing.paidAt': 'Tanggal bayar',
  'billing.amount': 'Jumlah',
  'billing.method': 'Metode',
  'billing.note': 'Catatan',
  'billing.savePayment': 'Simpan pembayaran',
  'billing.methodPlaceholder': 'Transfer, tunai, ...',
  'billing.billTitle': 'Tagih dari waktu',
  'billing.selectClient': 'Pilih klien…',
  'billing.noBillable': 'Tidak ada catatan waktu siap tagih untuk klien ini.',
  'billing.charge': 'Tagih',
  'billing.income': 'Pemasukan (IDR)',

  'overview.title': 'Ringkasan',
  'overview.eyebrow': 'Ruang kerja',
  'work.title': 'Kerja',
  'work.all': 'Semua',
  'work.eyebrow': 'Pengerjaan',
  'work.confirmDelete': 'Hapus "{name}"?',

  'billing.title': 'Tagihan',
  'billing.eyebrow': 'Tagihan',

  'overview.clients': 'Klien',
  'overview.projects': 'Project',
  'overview.income': 'Pemasukan',
  'overview.openInvoices': 'Invoice terbuka',
  'overview.activeProjects': 'Project aktif',
  'overview.invoicesPaid': 'Lunas',
  'overview.unavailable': 'Ringkasan tidak tersedia.',

  'server.eyebrow': 'Infrastruktur',
  'server.title': 'Server',
  'server.servicesUp': '{up} dari {total} layanan hidup',
  'server.monitorsTitle': 'Monitor',
  'server.filterAll': 'Semua',
  'server.filterApi': 'API',
  'server.filterWeb': 'Web',
  'server.filterInfra': 'Infrastruktur',
  'server.secApi': 'Backend (API)',
  'server.secWeb': 'Frontend (Web)',
  'server.secInfra': 'Infrastruktur',
  'server.pending': 'Menunggu',
  'server.uptime24hTitle': 'Uptime 24 jam terakhir',
  'server.incidentsTitle': 'Insiden terakhir',
  'server.ongoing': 'berlangsung',
  'server.copyToken': 'Salin token push',

  'server.mapTitle': 'Peta operasi',
  'server.legendActivity': 'Berkedip = aktivitas',
  'server.mapHint':
    'Tiap bola adalah satu layanan, langsung dari data server. Paket bergerak saat health check; inti berdenyut mengikuti beban.',
  'server.host': 'Host',
  'server.load': 'Beban 1 menit',
  'server.memory': 'Memori tersedia',
  'server.disk': 'Disk terpakai',
  'server.of': 'dari',
  'server.free': 'bebas',
  'server.flowTitle': 'Alur kerja',
  'server.layersTitle': 'Layanan',
  'server.name': 'Nama',
  'server.status': 'Status',
  'server.http': 'HTTP',
  'server.time': 'Waktu',
  'server.up': 'Hidup',
  'server.down': 'Mati',
  'server.live': 'Langsung',
  'server.disconnected': 'Terputus',
  'server.updated': 'diperbarui',
  'server.logsTitle': 'Log deploy',
  'server.logTitle': 'Log deploy: {project}',
  'server.logError': 'Gagal memuat log',
  'server.logEmpty': '(kosong)',
  'server.emptyServices': 'Tidak ada target layanan.',
  'server.noData': 'Tanpa data',
  'server.category': 'Kategori',

  'cms.title': 'Blog',
  'cms.lead': 'Halaman blog belum dibangun.',
  'cms.body':
    'Rencananya: kelola artikel (markdown) yang dipublikasikan ke qouver.com lewat commit, situs tetap statis. Belum ada yang bisa ditampilkan.',

  'error.docTitle': 'Kesalahan · fond',
  'error.title': 'Terjadi kesalahan',
  'error.body': 'Halaman tidak bisa ditampilkan.',
  'error.backHome': 'Kembali ke ringkasan',
  'scene.error': '3D gagal dimuat'
};

const catalogs: Record<Locale, Dict> = { en, id };

/**
 * i18n ringan berbasis runes. English = default.
 * `t(key, params)` mengganti {placeholder}.
 */
class I18nStore {
  locale = $state<Locale>('en');

  init() {
    if (!browser) return;
    const saved = localStorage.getItem(KEY) as Locale | null;
    if (saved && SUPPORTED.includes(saved)) {
      this.locale = saved;
    } else {
      const nav = navigator.language?.toLowerCase() ?? 'en';
      this.locale = nav.startsWith('id') ? 'id' : 'en';
    }
    document.documentElement.lang = this.locale;
  }

  set(locale: Locale) {
    this.locale = locale;
    if (browser) {
      localStorage.setItem(KEY, locale);
      document.documentElement.lang = locale;
    }
  }

  toggle() {
    this.set(this.locale === 'en' ? 'id' : 'en');
  }

  /** Terjemahkan kunci; fallback ke English, lalu ke kunci itu sendiri. */
  t(key: string, params?: Record<string, string | number>): string {
    const table = catalogs[this.locale] ?? en;
    let text = table[key] ?? en[key] ?? key;
    if (params) {
      for (const [k, v] of Object.entries(params)) {
        text = text.replaceAll(`{${k}}`, String(v));
      }
    }
    return text;
  }

  /** Locale tag untuk Intl (angka/tanggal). */
  intlLocale(): string {
    return this.locale === 'id' ? 'id-ID' : 'en-US';
  }
}

export const i18n = new I18nStore();

/** Pintasan: `t('key')` di komponen. */
export function t(key: string, params?: Record<string, string | number>): string {
  return i18n.t(key, params);
}
