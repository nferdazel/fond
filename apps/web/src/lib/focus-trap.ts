/**
 * Keyboard containment for dialogs.
 *
 * Shared by `Modal` and the mobile account drawer so both behave the same:
 * focus moves into the panel, Tab and Shift+Tab cycle inside it, Escape closes,
 * and the control that opened it gets focus back on close.
 */
const FOCUSABLE =
  'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

export type FocusTrap = {
  onkeydown: (e: KeyboardEvent) => void;
  activate: () => void;
  deactivate: () => void;
};

export function createFocusTrap(getPanel: () => HTMLElement | undefined, onClose: () => void) {
  let lastFocused: HTMLElement | null = null;
  let active = false;

  function items(): HTMLElement[] {
    const panel = getPanel();
    if (!panel) return [];
    return Array.from(panel.querySelectorAll<HTMLElement>(FOCUSABLE)).filter(
      (el) => el.offsetParent !== null
    );
  }

  function onkeydown(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      onClose();
      return;
    }
    if (e.key !== 'Tab') return;
    const list = items();
    if (list.length === 0) {
      e.preventDefault();
      getPanel()?.focus();
      return;
    }
    const first = list[0];
    const last = list[list.length - 1];
    if (e.shiftKey && document.activeElement === first) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && document.activeElement === last) {
      e.preventDefault();
      first.focus();
    }
  }

  function activate() {
    const panel = getPanel();
    if (!panel) return;
    if (!active) {
      lastFocused = document.activeElement as HTMLElement | null;
      active = true;
    }
    (items()[0] ?? panel).focus();
  }

  function deactivate() {
    if (!active) return;
    active = false;
    if (lastFocused) {
      lastFocused.focus();
      lastFocused = null;
    }
  }

  return { onkeydown, activate, deactivate } satisfies FocusTrap;
}
