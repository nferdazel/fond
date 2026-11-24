<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { t } from '$lib/i18n.svelte';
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
    if (!auth.user && !onLogin) goto('/login');
    else if (auth.user && onLogin) goto('/');
  });

  // The account menu closes whenever the route changes.
  $effect(() => {
    void page.url.pathname;
    menuOpen = false;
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
    await goto('/login');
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

    <!-- No bar, no rail, nothing pinned: the wordmark and the nav are the first
         row of the document and they scroll away with it. -->
    <header class="colophon">
      <a class="wordmark" href="/">fond<span class="dot">.</span></a>

      <nav class="tabs" aria-label={t('nav.mainLabel')}>
        {#each nav as item (item.href)}
          <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
            {t(item.key)}
          </a>
        {/each}
      </nav>

      <div class="topright">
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
          <span class="menu-sub mono">@{auth.user.username}</span>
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
    font-family: var(--font-serif);
    font-weight: 300;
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

  .shell {
    display: flex;
    flex-direction: column;
    min-height: 100dvh;
    background-color: var(--canvas);
  }

  /* One row: wordmark, nav, tools. Nothing is sticky, nothing has a fill. */
  .colophon {
    width: 100%;
    max-width: calc(var(--measure) + var(--page-pad) * 2);
    margin-inline: auto;
    padding: var(--space-5) var(--page-pad) 0;
    display: flex;
    align-items: baseline;
    gap: var(--space-6);
    user-select: none;
  }

  .wordmark {
    font-family: var(--font-serif);
    font-weight: 400;
    font-size: 1.625rem;
    letter-spacing: -0.01em;
    line-height: 1;
    text-decoration: none;
    color: var(--text);
    flex-shrink: 0;
  }

  .wordmark .dot {
    color: var(--text);
  }

  .tabs {
    display: flex;
    align-items: baseline;
    gap: var(--space-6);
    min-width: 0;
  }

  .tabs a {
    display: inline-flex;
    align-items: center;
    min-height: 32px;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    text-decoration: none;
    white-space: nowrap;
    transition: color var(--motion);
  }

  .tabs a:hover {
    color: var(--text);
  }

  .tabs a[aria-current='page'] {
    color: var(--text);
    text-decoration: underline;
    text-underline-offset: 5px;
  }

  .topright {
    margin-left: auto;
    display: flex;
    align-items: baseline;
    gap: var(--space-5);
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .themebtn,
  .account {
    min-height: 32px;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    padding: 0;
  }

  .themebtn:hover,
  .account:hover {
    color: var(--text);
  }

  /* Content */
  .content {
    width: 100%;
    max-width: calc(var(--measure) + var(--page-pad) * 2);
    margin-inline: auto;
    padding: var(--space-7) var(--page-pad) var(--space-8);
    min-width: 0;
  }

  /* /server owns the viewport: one shift, one screen. It takes whatever the
     colophon leaves instead of subtracting a guessed height. */
  .content.full {
    max-width: none;
    flex: 1;
    min-height: 0;
    overflow: hidden;
    display: flex;
    flex-direction: column;
    padding: var(--space-4) var(--page-pad) var(--space-5);
  }

  /* The skip link's own target. */
  .content:focus {
    outline: 2px solid var(--text);
    outline-offset: -2px;
  }

  /* Account menu: a floating sheet, the only filled object in the shell. */
  /* Click-away only: the scrim belongs to modals, not to a popover. */
  .menu-backdrop {
    position: fixed;
    inset: 0;
    z-index: 40;
  }

  .account-menu {
    position: fixed;
    top: 4.5rem;
    right: var(--page-pad);
    z-index: 45;
    width: 15rem;
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    padding: var(--space-4);
    background: var(--surface);
    border-radius: 0;
    box-shadow: var(--shadow-float);
  }

  .menu-user {
    display: flex;
    flex-direction: column;
    gap: 1px;
    padding-bottom: var(--space-2);
    overflow: hidden;
  }

  .menu-name {
    font-family: var(--font-serif);
    font-size: var(--fs-h3);
    font-weight: 400;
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

  /* The theme switch is two text rows with aria-pressed, not a segmented control. */
  .menu-theme {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
  }

  .seg-btn {
    justify-content: flex-start;
    min-height: var(--control-sm);
    font-size: var(--fs-data);
    color: var(--text-muted);
    padding: 0;
  }

  .seg-btn:hover {
    color: var(--text);
  }

  .seg-btn.active {
    color: var(--text);
    text-decoration: underline;
    text-underline-offset: 5px;
  }

  .menu-logout {
    justify-content: flex-start;
    min-height: var(--control-md);
    font-size: var(--fs-data);
    color: var(--text-muted);
    padding: 0;
  }

  .menu-logout:hover {
    color: var(--mark);
  }

  /* Phone: the nav wraps onto its own row under the wordmark. */
  @media (max-width: 719px) {
    .colophon {
      flex-wrap: wrap;
      gap: var(--space-3) var(--space-5);
      padding-top: var(--space-4);
    }

    .tabs {
      order: 3;
      flex-basis: 100%;
      gap: var(--space-5);
    }

    .content {
      padding-top: var(--space-5);
    }

    .content.full {
      height: auto;
      min-height: calc(100dvh - 8rem);
      overflow: visible;
    }

    .account-menu {
      top: 4rem;
      right: var(--page-pad);
      left: var(--page-pad);
      width: auto;
    }
  }

  /* Touch: the shell's only controls still get a thumb-sized box. */
  @media (pointer: coarse) {
    .themebtn,
    .account,
    .seg-btn,
    .menu-logout {
      min-height: var(--control-touch);
    }
  }
</style>
