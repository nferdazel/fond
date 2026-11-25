<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { resolve } from '$app/paths';
  import { onMount } from 'svelte';
  import Toast from '$components/Toast.svelte';
  import { createFocusTrap } from '$lib/focus-trap';

  let { children } = $props();

  const nav = [
    { href: '/', key: 'nav.overview' },
    { href: '/work', key: 'nav.work' },
    { href: '/invoice', key: 'nav.billing' },
    { href: '/server', key: 'nav.server' }
  ] as const;

  let menuOpen = $state(false);
  let drawerOpen = $state(false);

  const isLoginPage = $derived(page.url.pathname === '/login');

  const currentLabel = $derived(
    nav.find((item) => isActive(item.href)) ? t(nav.find((item) => isActive(item.href))!.key) : ''
  );

  onMount(() => {
    theme.init();
    auth.init();
    auth.load();
  });

  $effect(() => {
    const path = page.url.pathname;
    if (!auth.ready) return;
    // A boot that never got an answer keeps the retry screen, not /login:
    // redirecting there would claim the session is over when it is unknown.
    if (auth.bootFailed && !auth.user) return;
    const onLogin = path === '/login';
    if (!auth.user && !onLogin) goto(resolve('/login'));
    else if (auth.user && onLogin) goto(resolve('/'));
  });

  // The account menu and the drawer close whenever the route changes.
  $effect(() => {
    void page.url.pathname;
    menuOpen = false;
    drawerOpen = false;
  });

  let menuEl: HTMLDivElement | undefined = $state();
  const menuTrap = createFocusTrap(
    () => menuEl,
    () => closeMenu()
  );

  $effect(() => {
    if (menuOpen) menuTrap.activate();
    else menuTrap.deactivate();
  });

  function closeMenu() {
    menuOpen = false;
  }

  async function logout() {
    closeMenu();
    await auth.logout();
    await goto(resolve('/login'));
  }

  function isActive(href: string): boolean {
    const path = page.url.pathname;
    return href === '/' ? path === '/' : path === href || path.startsWith(href + '/');
  }
</script>

<svelte:window onkeydown={menuOpen ? menuTrap.onkeydown : undefined} />

{#if !auth.ready}
  <div class="boot band-label">{t('app.loading')}</div>
{:else if auth.bootFailed && !auth.user}
  <main class="guest">
    <div class="boot-fail">
      <p class="boot-fail-title">{t('app.bootFailed')}</p>
      <p class="boot-fail-body">{t('app.bootFailedBody')}</p>
      <button type="button" onclick={() => auth.load()}>{t('common.reload')}</button>
    </div>
  </main>
{:else if isLoginPage && !auth.user}
  <main class="guest">
    {@render children()}
  </main>
  <Toast />
{:else if auth.user}
  <div class="shell">
    <a class="skip-link" href="#konten">{t('nav.skip')}</a>

    <aside id="sidebar" class="sidebar" class:open={drawerOpen} aria-label={t('nav.mainLabel')}>
      <a class="wordmark" href={resolve('/')}>fond</a>

      <nav class="nav">
        {#each nav as item (item.href)}
          <a href={resolve(item.href)} aria-current={isActive(item.href) ? 'page' : undefined}>
            {t(item.key)}
          </a>
        {/each}
      </nav>
    </aside>

    {#if drawerOpen}
      <button
        type="button"
        class="drawer-backdrop"
        aria-label={t('nav.closeMenu')}
        onclick={() => (drawerOpen = false)}
      ></button>
    {/if}

    <div class="frame">
      <header class="topbar">
        <button
          type="button"
          class="drawer-toggle"
          aria-label={drawerOpen ? t('nav.closeMenu') : t('nav.openMenu')}
          aria-expanded={drawerOpen}
          aria-controls="sidebar"
          onclick={() => (drawerOpen = !drawerOpen)}
        >
          <span class="bar"></span>
          <span class="bar"></span>
          <span class="bar"></span>
        </button>

        <span class="topbar-title">{currentLabel}</span>

        <div class="topbar-right">
          <button
            type="button"
            class="themebtn"
            onclick={() => theme.toggle()}
            aria-label={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
          >
            {theme.current === 'dark' ? 'Light' : 'Dark'}
          </button>
          <button
            type="button"
            class="account"
            onclick={() => (menuOpen = !menuOpen)}
            aria-expanded={menuOpen}
            aria-controls="account-menu"
            aria-label={t('nav.account')}
          >
            {auth.user.displayName}
          </button>
        </div>
      </header>

      <main id="konten" class="content" class:full={page.url.pathname === '/server'} tabindex="-1">
        {@render children()}
      </main>
    </div>

    {#if menuOpen}
      <div
        class="menu-backdrop"
        onclick={closeMenu}
        onkeydown={(e) => e.key === 'Enter' && closeMenu()}
        role="presentation"
      ></div>
      <div
        id="account-menu"
        class="account-menu"
        role="dialog"
        aria-modal="true"
        aria-label={t('nav.account')}
        tabindex="-1"
        bind:this={menuEl}
      >
        <div class="menu-user">
          <span class="menu-name">{auth.user.displayName}</span>
          <span class="menu-sub">{auth.user.username}</span>
        </div>

        <div class="menu-theme" role="group" aria-label={t('nav.theme')}>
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

        <button type="button" class="menu-logout" onclick={logout}>{t('nav.logout')}</button>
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

  .boot-fail {
    max-width: 32rem;
    margin: 15vh auto 0;
    padding: 0 var(--page-pad);
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }

  .boot-fail-title {
    margin: 0;
    font-weight: 600;
    font-size: var(--fs-h2);
    color: var(--text);
  }

  .boot-fail-body {
    margin: 0;
    color: var(--text-muted);
  }

  /* The guest surface is the whole viewport: the login door owns its own
     layout and must not be re-centred by the shell. */
  .guest {
    min-height: 100dvh;
  }

  /* Frame: 236px sidebar, 56px top bar, content on the canvas. */
  .shell {
    display: grid;
    grid-template-columns: var(--sidebar-width) minmax(0, 1fr);
    min-height: 100dvh;
    background-color: var(--canvas);
  }

  .sidebar {
    display: flex;
    flex-direction: column;
    gap: var(--space-6);
    width: var(--sidebar-width);
    padding: var(--space-4) var(--space-3);
    background: var(--surface);
    border-right: 1px solid var(--line);
    position: sticky;
    top: 0;
    height: 100dvh;
    overflow-y: auto;
  }

  .wordmark {
    display: inline-flex;
    align-items: center;
    min-height: 32px;
    padding: 0 var(--space-2);
    font-size: 1.125rem;
    font-weight: 600;
    letter-spacing: -0.01em;
    text-decoration: none;
    color: var(--text);
  }

  .nav {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .nav a {
    display: flex;
    align-items: center;
    min-height: 36px;
    padding: 0 var(--space-2);
    border-radius: var(--radius-sm);
    font-size: var(--fs-body);
    font-weight: 500;
    color: var(--text-muted);
    text-decoration: none;
    transition:
      color var(--motion),
      background-color var(--motion);
  }

  .nav a:hover {
    color: var(--text);
    background: var(--surface-2);
  }

  .nav a[aria-current='page'] {
    color: var(--accent);
    background: var(--accent-soft);
  }

  .frame {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }

  .topbar {
    position: sticky;
    top: 0;
    z-index: 20;
    display: flex;
    align-items: center;
    gap: var(--space-3);
    height: var(--topbar-height);
    padding: 0 var(--space-4);
    background: var(--surface);
    border-bottom: 1px solid var(--line);
  }

  .topbar-title {
    font-size: var(--fs-body);
    font-weight: 500;
    color: var(--text);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .topbar-right {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: var(--space-4);
  }

  .themebtn,
  .account {
    min-height: 32px;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    padding: 0;
    background: none;
    border: 0;
    cursor: pointer;
  }

  .themebtn:hover,
  .account:hover {
    color: var(--text);
  }

  .drawer-toggle {
    display: none;
    flex-direction: column;
    justify-content: center;
    gap: 4px;
    width: 32px;
    height: 32px;
    padding: 0;
    background: none;
    border: 0;
    cursor: pointer;
  }

  .drawer-toggle .bar {
    display: block;
    width: 16px;
    height: 2px;
    margin-inline: auto;
    background: var(--text);
    border-radius: 1px;
  }

  /* Content */
  .content {
    width: 100%;
    max-width: var(--measure);
    margin-inline: auto;
    padding: var(--space-5) var(--page-pad) var(--space-7);
    min-width: 0;
  }

  /* /server owns the viewport: one shift, one screen. */
  .content.full {
    max-width: none;
    flex: 1;
    min-height: 0;
    overflow: hidden;
    display: flex;
    flex-direction: column;
    padding: var(--space-4) var(--space-5) var(--space-5);
  }

  .content:focus {
    outline: 2px solid var(--accent);
    outline-offset: -2px;
  }

  /* Account menu: the floating sheet above the top bar. */
  .menu-backdrop {
    position: fixed;
    inset: 0;
    z-index: 40;
  }

  .account-menu {
    position: fixed;
    top: calc(var(--topbar-height) + var(--space-2));
    right: var(--space-4);
    z-index: 45;
    width: 15rem;
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    padding: var(--space-4);
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    box-shadow: var(--shadow-float);
  }

  .menu-user {
    display: flex;
    flex-direction: column;
    gap: 1px;
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
    overflow: hidden;
  }

  .menu-name {
    font-size: var(--fs-body);
    font-weight: 600;
    color: var(--text);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .menu-sub {
    font-size: var(--fs-data);
    color: var(--text-muted);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .menu-theme {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .seg-btn {
    justify-content: flex-start;
    min-height: var(--control-sm);
    font-size: var(--fs-data);
    color: var(--text-muted);
    padding: 0 var(--space-2);
    background: none;
    border: 0;
    border-radius: var(--radius-sm);
    cursor: pointer;
  }

  .seg-btn:hover {
    color: var(--text);
    background: var(--surface-2);
  }

  .seg-btn.active {
    color: var(--accent);
    background: var(--accent-soft);
  }

  .menu-logout {
    justify-content: flex-start;
    min-height: var(--control-md);
    font-size: var(--fs-data);
    color: var(--text-muted);
    padding: 0 var(--space-2);
    background: none;
    border: 0;
    border-radius: var(--radius-sm);
    cursor: pointer;
  }

  .menu-logout:hover {
    color: var(--mark);
  }

  /* Drawer below 900px: the sidebar leaves the grid and slides over content. */
  @media (max-width: 899px) {
    .shell {
      grid-template-columns: minmax(0, 1fr);
    }

    .sidebar {
      position: fixed;
      inset: 0 auto 0 0;
      z-index: 50;
      transform: translateX(-100%);
      transition: transform var(--motion-slow);
      box-shadow: var(--shadow-float);
    }

    .sidebar.open {
      transform: translateX(0);
    }

    .drawer-backdrop {
      position: fixed;
      inset: 0;
      z-index: 45;
      background: var(--scrim);
      border: 0;
      padding: 0;
    }

    .drawer-toggle {
      display: flex;
    }

    .topbar {
      padding-inline: var(--space-3);
    }

    .content.full {
      overflow: visible;
      min-height: calc(100dvh - var(--topbar-height));
    }
  }

  /* Touch: every shell control still gets a thumb-sized box. */
  @media (pointer: coarse) {
    .themebtn,
    .account,
    .seg-btn,
    .menu-logout,
    .nav a {
      min-height: var(--control-touch);
    }
  }
</style>
