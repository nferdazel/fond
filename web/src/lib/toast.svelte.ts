/**
 * Toast ringan global: umpan balik aksi (simpan/hapus) lewat aria-live.
 * Dipakai dari mana saja: `toast.show('Tersimpan')`.
 */
class ToastStore {
  message = $state('');
  kind = $state<'info' | 'error'>('info');
  private timer: ReturnType<typeof setTimeout> | null = null;

  show(message: string, kind: 'info' | 'error' = 'info') {
    this.message = message;
    this.kind = kind;
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => (this.message = ''), 3500);
  }

  error(message: string) {
    this.show(message, 'error');
  }

  clear() {
    this.message = '';
  }
}

export const toast = new ToastStore();
