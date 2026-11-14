<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { i18n, t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { onMount } from 'svelte';
  import Toast from '$components/Toast.svelte';
  import { createFocusTrap } from '$lib/focus-trap';

  let { children } = $props();

  const nav = [
    { href: '/', key: 'nav.overview' },
    { href: '/work', key: 'nav.work' },
    { href: '/invoice', key: 'nav.billing' },
    { href: '/server', key: 'nav.server' }
  ];

  let menuOpen = $state(false);

  const isLoginPage = $derived(page.url.pathname === '/login');

  onMount(() => {
    i18n.init();
    theme.init();
    auth.init();
    auth.load();
  });

  $effect(() => {
    const path = page.url.pathname;
    if (!auth.ready) return;
    const onLogin = path === '/login';
    if (!auth.user && !onLogin) goto('/login');
    else if (auth.user && onLogin) goto('/');
  });

  // Tutup drawer saat berpindah halaman
  $effect(() => {
    // pantau url pathname
    void page.url.pathname;
    menuOpen = false;
  });

  // Kunci scroll saat drawer terbuka
  $effect(() => {
    if (typeof document !== 'undefined') {
      document.body.style.overflow = menuOpen ? 'hidden' : '';
    }
  });

  async function logout() {
    menuOpen = false;
    await auth.logout();
    await goto('/login');
  }

  function isActive(href: string): boolean {
    return page.url.pathname === href;
  }

  let drawerEl: HTMLDivElement | undefined = $state();
  const drawerTrap = createFocusTrap(
    () => drawerEl,
    () => closeMenu()
  );

  function toggleMenu() {
    menuOpen = !menuOpen;
  }

  function closeMenu() {
    menuOpen = false;
  }

  // The drawer declares aria-modal, so focus has to move in, stay in and come back.
  $effect(() => {
    if (menuOpen) {
      drawerTrap.activate();
    } else {
      drawerTrap.deactivate();
    }
  });
</script>

<svelte:window onkeydown={menuOpen ? drawerTrap.onkeydown : undefined} />

<a class="skip-link" href="#konten">{t('nav.skip')}</a>

{#if !auth.ready}
  <div class="boot eyebrow">{t('app.loading')}</div>
{:else if isLoginPage && !auth.user}
  <main class="guest">
    {@render children()}
  </main>
  <Toast />
{:else if auth.user}
  <div class="shell">
    <!-- Desktop Sidebar -->
    <aside class="sidebar">
      <div class="brand-row">
        <a class="wordmark" href="/">
          <span class="brand-title">fond</span>
          <span class="brand-badge">INSTRUMENT</span>
        </a>
      </div>

      <nav class="side-nav" aria-label={t('nav.mainLabel')}>
        {#each nav as item (item.href)}
          <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
            <span class="nav-label">{t(item.key)}</span>
          </a>
        {/each}
      </nav>

      <div class="side-foot">
        <div class="user-card">
          <div class="user-avatar" aria-hidden="true">
            {auth.user.displayName.charAt(0).toUpperCase()}
          </div>
          <div class="user-meta">
            <span class="user-name" title={auth.user.displayName}>{auth.user.displayName}</span>
            <span class="user-sub tabular mono" title={auth.user.username}
              >@{auth.user.username}</span
            >
          </div>
        </div>

        <div class="side-controls">
          <div class="segmented-control" role="group" aria-label={t('nav.language')}>
            <button
              type="button"
              class="seg-btn"
              class:active={i18n.locale === 'en'}
              onclick={() => i18n.set('en')}
              aria-pressed={i18n.locale === 'en'}
            >
              EN
            </button>
            <button
              type="button"
              class="seg-btn"
              class:active={i18n.locale === 'id'}
              onclick={() => i18n.set('id')}
              aria-pressed={i18n.locale === 'id'}
            >
              ID
            </button>
          </div>

          <div class="segmented-control" role="group" aria-label={t('nav.theme')}>
            <button
              type="button"
              class="seg-btn"
              class:active={theme.current === 'light'}
              onclick={() => theme.current === 'dark' && theme.toggle()}
              aria-pressed={theme.current === 'light'}
            >
              LIGHT
            </button>
            <button
              type="button"
              class="seg-btn"
              class:active={theme.current === 'dark'}
              onclick={() => theme.current === 'light' && theme.toggle()}
              aria-pressed={theme.current === 'dark'}
            >
              DARK
            </button>
          </div>

          <button type="button" class="logout-btn" onclick={logout}>
            {t('nav.logout')}
          </button>
        </div>
      </div>
    </aside>

    <!-- Mobile Top Bar -->
    <header class="mobile-header">
      <a class="wordmark" href="/">
        <span class="brand-title">fond</span>
      </a>
      <button
        type="button"
        class="mobile-menu-trigger"
        onclick={toggleMenu}
        aria-expanded={menuOpen}
        aria-controls="account-drawer"
        aria-label={menuOpen ? t('nav.closeMenu') : t('nav.openMenu')}
      >
        <span class="mobile-avatar" aria-hidden="true">
          {auth.user.displayName.charAt(0).toUpperCase()}
        </span>
        <span class="mobile-user-name">{auth.user.displayName}</span>
      </button>
    </header>

    <!-- Main Content Area -->
    <main id="konten" class="content" class:full={page.url.pathname === '/server'} tabindex="-1">
      {@render children()}
    </main>

    <!-- Mobile Bottom Navigation -->
    <nav class="bottom-nav" aria-label={t('nav.mainLabel')}>
      {#each nav as item (item.href)}
        <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
          <span class="bottom-nav-label">{t(item.key)}</span>
        </a>
      {/each}
      <button
        type="button"
        class="bottom-nav-btn"
        class:active={menuOpen}
        onclick={toggleMenu}
        aria-expanded={menuOpen}
        aria-controls="account-drawer"
        aria-label={t('nav.account')}
      >
        <span class="bottom-nav-label">{t('nav.account')}</span>
      </button>
    </nav>

    <!-- Mobile Account Drawer / Sheet -->
    {#if menuOpen}
      <div
        class="drawer-backdrop"
        onclick={closeMenu}
        onkeydown={(e) => e.key === 'Enter' && closeMenu()}
        role="presentation"
      ></div>
      <div
        id="account-drawer"
        class="drawer-sheet"
        role="dialog"
        aria-modal="true"
        aria-label={t('nav.account')}
        tabindex="-1"
        bind:this={drawerEl}
      >
        <div class="drawer-header">
          <div class="drawer-header-meta">
            <span class="eyebrow">fond · {t('nav.account')}</span>
            <div class="drawer-user-info">
              <span class="drawer-name">{auth.user.displayName}</span>
              <span class="drawer-username tabular mono">@{auth.user.username}</span>
            </div>
          </div>
          <button
            type="button"
            class="drawer-close"
            onclick={closeMenu}
            aria-label={t('nav.closeMenu')}
          >
            ✕
          </button>
        </div>

        <div class="drawer-body">
          <div class="drawer-section">
            <span class="eyebrow">{t('nav.language')}</span>
            <div class="segmented-control drawer-control" role="group">
              <button
                type="button"
                class="seg-btn"
                class:active={i18n.locale === 'en'}
                onclick={() => i18n.set('en')}
                aria-pressed={i18n.locale === 'en'}
              >
                English (EN)
              </button>
              <button
                type="button"
                class="seg-btn"
                class:active={i18n.locale === 'id'}
                onclick={() => i18n.set('id')}
                aria-pressed={i18n.locale === 'id'}
              >
                Indonesia (ID)
              </button>
            </div>
          </div>

          <div class="drawer-section">
            <span class="eyebrow">{t('nav.theme')}</span>
            <div class="segmented-control drawer-control" role="group">
              <button
                type="button"
                class="seg-btn"
                class:active={theme.current === 'light'}
                onclick={() => theme.current === 'dark' && theme.toggle()}
                aria-pressed={theme.current === 'light'}
              >
                Light
              </button>
              <button
                type="button"
                class="seg-btn"
                class:active={theme.current === 'dark'}
                onclick={() => theme.current === 'light' && theme.toggle()}
                aria-pressed={theme.current === 'dark'}
              >
                Dark
              </button>
            </div>
          </div>

          <div class="drawer-section">
            <span class="eyebrow">{t('nav.pages')}</span>
            <a class="drawer-link" href="/cms" onclick={closeMenu}>{t('cms.title')}</a>
          </div>

          <div class="drawer-actions">
            <button type="button" class="drawer-logout-btn" onclick={logout}>
              {t('nav.logout')}
            </button>
          </div>
        </div>
      </div>
    {/if}
  </div>
  <Toast />
{/if}

<style>
  .boot {
    padding: var(--space-6);
    color: var(--text-muted);
  }

  .guest {
    max-width: 28rem;
    margin: 0 auto;
    padding: var(--space-6) var(--space-4);
  }

  /* Shell Layout: Full viewport industrial grid */
  .shell {
    display: grid;
    grid-template-columns: 15rem 1fr;
    min-height: 100dvh;
    background-color: var(--canvas);
  }

  /* Desktop Sidebar */
  .sidebar {
    position: sticky;
    top: 0;
    align-self: start;
    height: 100dvh;
    display: flex;
    flex-direction: column;
    padding: var(--space-5) var(--space-3) var(--space-4);
    background: var(--surface);
    border-right: 1px solid var(--line);
    user-select: none;
    z-index: 10;
  }

  .brand-row {
    padding: 0 var(--space-3) var(--space-5);
    border-bottom: 1px solid var(--line);
    margin-bottom: var(--space-4);
  }

  .wordmark {
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
    text-decoration: none;
    color: var(--text);
  }

  .brand-title {
    font-size: 1.4rem;
    font-weight: 800;
    letter-spacing: -0.04em;
    color: var(--text);
    line-height: 1;
  }

  .brand-badge {
    font-size: var(--fs-micro);
    font-weight: 700;
    letter-spacing: 0.1em;
    color: var(--accent);
    padding: 1px 4px;
    border: 1px solid var(--accent-soft);
    border-radius: var(--radius-sm);
    line-height: 1;
  }

  /* Side Nav Links */
  .side-nav {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .side-nav a {
    display: flex;
    align-items: center;
    padding: 0.6rem 0.75rem;
    font-size: 0.88rem;
    font-weight: 500;
    color: var(--text-muted);
    text-decoration: none;
    border-radius: var(--radius-sm);
    border-left: 2px solid transparent;
    transition:
      color var(--motion),
      background-color var(--motion),
      border-color var(--motion);
  }

  .side-nav a:hover {
    color: var(--text);
    background: var(--surface-2);
  }

  .side-nav a[aria-current='page'] {
    color: var(--text);
    font-weight: 700;
    background: var(--surface-2);
    border-left: 2px solid var(--accent);
    padding-left: calc(0.75rem - 2px);
  }

  .nav-label {
    letter-spacing: -0.01em;
  }

  /* Sidebar Foot / User & Controls */
  .side-foot {
    margin-top: auto;
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    padding-top: var(--space-4);
    border-top: 1px solid var(--line);
  }

  .user-card {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    padding: var(--space-2) var(--space-1);
  }

  .user-avatar {
    width: 32px;
    height: 32px;
    border-radius: var(--radius-sm);
    background: var(--surface-2);
    border: 1px solid var(--line);
    color: var(--text);
    font-weight: 700;
    font-size: 0.82rem;
    display: flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
  }

  .user-meta {
    display: flex;
    flex-direction: column;
    overflow: hidden;
  }

  .user-name {
    font-size: 0.85rem;
    font-weight: 600;
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .user-sub {
    font-size: var(--fs-micro);
    color: var(--text-muted);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .side-controls {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  /* Segmented Controls (Lang & Theme) */
  .segmented-control {
    display: grid;
    grid-template-columns: 1fr 1fr;
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 2px;
    gap: 2px;
  }

  .seg-btn {
    min-height: 28px;
    padding: 2px 6px;
    font-size: var(--fs-micro);
    font-weight: 600;
    letter-spacing: 0.04em;
    color: var(--text-muted);
    background: transparent;
    border: 1px solid transparent;
    border-radius: 2px;
    cursor: pointer;
    transition:
      color var(--motion),
      background-color var(--motion),
      border-color var(--motion);
  }

  .seg-btn:hover {
    color: var(--text);
  }

  .seg-btn.active {
    color: var(--text);
    background: var(--surface);
    border-color: var(--line);
    box-shadow: 0 1px 2px rgba(0, 0, 0, 0.04);
  }

  .logout-btn {
    min-height: 32px;
    padding: 4px 8px;
    font-size: var(--fs-small);
    font-weight: 600;
    color: var(--text-muted);
    background: transparent;
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    cursor: pointer;
    transition:
      color var(--motion),
      background-color var(--motion),
      border-color var(--motion);
  }

  .logout-btn:hover {
    color: var(--danger);
    background: var(--danger-soft);
    border-color: var(--danger);
  }

  /* Content area */
  .content {
    padding: var(--space-5) var(--space-6);
    min-width: 0;
  }

  .content.full {
    height: 100dvh;
    overflow: hidden;
    display: flex;
    flex-direction: column;
  }

  .content:focus {
    outline: none;
  }

  /* Mobile Elements (Hidden on Desktop) */
  .mobile-header,
  .bottom-nav,
  .drawer-backdrop,
  .drawer-sheet {
    display: none;
  }

  /* Mobile Responsive Shell */
  @media (max-width: 860px) {
    .shell {
      grid-template-columns: 1fr;
    }

    .sidebar {
      display: none;
    }

    /* Mobile Header */
    .mobile-header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      height: 52px;
      padding: 0 var(--space-4);
      background: var(--surface);
      border-bottom: 1px solid var(--line);
      position: sticky;
      top: 0;
      z-index: 30;
    }

    .mobile-menu-trigger {
      display: flex;
      align-items: center;
      gap: var(--space-2);
      min-height: 44px;
      padding: 0.2rem 0.6rem;
      background: var(--surface-2);
      border: 1px solid var(--line);
      border-radius: var(--radius-sm);
      color: var(--text);
      cursor: pointer;
    }

    .mobile-avatar {
      width: 24px;
      height: 24px;
      border-radius: 2px;
      background: var(--accent);
      color: var(--accent-contrast);
      font-weight: 700;
      font-size: 0.72rem;
      display: flex;
      align-items: center;
      justify-content: center;
    }

    .mobile-user-name {
      font-size: var(--fs-small);
      font-weight: 600;
      max-width: 6rem;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    .content {
      padding: var(--space-4) var(--space-3);
      padding-bottom: calc(64px + env(safe-area-inset-bottom) + var(--space-4));
    }

    .content.full {
      height: auto;
      min-height: calc(100dvh - 52px);
      overflow: visible;
    }

    /* Mobile Bottom Navigation */
    .bottom-nav {
      display: flex;
      position: fixed;
      inset: auto 0 0 0;
      height: calc(54px + env(safe-area-inset-bottom));
      z-index: 40;
      background: var(--surface);
      border-top: 1px solid var(--line);
      padding-bottom: env(safe-area-inset-bottom);
    }

    .bottom-nav a,
    .bottom-nav-btn {
      flex: 1;
      min-height: 48px;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      padding: 0.4rem 0.2rem;
      text-align: center;
      color: var(--text-muted);
      text-decoration: none;
      background: transparent;
      border: none;
      border-radius: 0;
      cursor: pointer;
      box-shadow: none;
      transition:
        color var(--motion),
        background-color var(--motion);
    }

    .bottom-nav-label {
      font-size: var(--fs-micro);
      font-weight: 600;
      letter-spacing: 0.02em;
    }

    .bottom-nav a:hover,
    .bottom-nav-btn:hover {
      background: var(--surface-2);
      color: var(--text);
    }

    .bottom-nav a[aria-current='page'],
    .bottom-nav-btn.active {
      color: var(--accent);
      box-shadow: inset 0 2px 0 var(--accent);
      font-weight: 700;
    }

    /* Mobile Drawer / Sheet */
    .drawer-backdrop {
      display: block;
      position: fixed;
      inset: 0;
      z-index: 50;
      background: rgba(0, 0, 0, 0.45);
      backdrop-filter: none;
      animation: fadeIn 120ms ease;
    }

    .drawer-sheet {
      display: flex;
      flex-direction: column;
      position: fixed;
      inset: auto 0 0 0;
      max-height: 85vh;
      z-index: 55;
      background: var(--surface);
      border-top: 1px solid var(--line);
      border-top-left-radius: var(--radius-lg);
      border-top-right-radius: var(--radius-lg);
      padding: var(--space-4) var(--space-4) calc(var(--space-6) + env(safe-area-inset-bottom));
      box-shadow: 0 -8px 24px rgba(0, 0, 0, 0.2);
      animation: slideUp 140ms cubic-bezier(0.16, 1, 0.3, 1);
    }

    .drawer-header {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      padding-bottom: var(--space-4);
      border-bottom: 1px solid var(--line);
      margin-bottom: var(--space-4);
    }

    .drawer-header-meta {
      display: flex;
      flex-direction: column;
      gap: 0.2rem;
    }

    .drawer-user-info {
      display: flex;
      align-items: baseline;
      gap: var(--space-2);
    }

    .drawer-name {
      font-size: 1.15rem;
      font-weight: 700;
      color: var(--text);
    }

    .drawer-username {
      font-size: var(--fs-micro);
      color: var(--text-muted);
    }

    .drawer-close {
      width: 44px;
      height: 44px;
      min-height: 44px;
      display: flex;
      align-items: center;
      justify-content: center;
      border: 1px solid var(--line);
      border-radius: var(--radius-sm);
      background: var(--surface-2);
      color: var(--text);
      font-size: 1rem;
      cursor: pointer;
      padding: 0;
    }

    .drawer-body {
      display: flex;
      flex-direction: column;
      gap: var(--space-5);
    }

    .drawer-section {
      display: flex;
      flex-direction: column;
      gap: var(--space-2);
    }

    .drawer-control {
      grid-template-columns: 1fr 1fr;
    }

    .drawer-control .seg-btn {
      min-height: 44px;
      font-size: var(--fs-small);
      padding: 0.5rem;
    }

    .drawer-link {
      display: inline-flex;
      align-items: center;
      min-height: 44px;
      color: var(--text);
      font-weight: 600;
      text-decoration: none;
    }

    .drawer-link:hover {
      color: var(--accent);
    }

    .drawer-actions {
      margin-top: var(--space-2);
    }

    .drawer-logout-btn {
      width: 100%;
      min-height: 44px;
      font-size: var(--fs-body);
      font-weight: 600;
      color: var(--danger);
      background: var(--danger-soft);
      border: 1px solid color-mix(in srgb, var(--danger) 40%, var(--line));
      border-radius: var(--radius-sm);
      cursor: pointer;
    }
  }

  @keyframes fadeIn {
    from {
      opacity: 0;
    }
    to {
      opacity: 1;
    }
  }

  @keyframes slideUp {
    from {
      transform: translateY(100%);
    }
    to {
      transform: translateY(0);
    }
  }
</style>
