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
  let scrollProgress = $state(0);

  const isLoginPage = $derived(page.url.pathname === '/login');

  onMount(() => {
    theme.init();
    auth.init();
    auth.load();

    // One frame per scroll: the bar is a position, not an animation.
    let frame = 0;
    const onScroll = () => {
      if (frame) return;
      frame = requestAnimationFrame(() => {
        frame = 0;
        const max = document.documentElement.scrollHeight - window.innerHeight;
        scrollProgress = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
      });
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
    return () => {
      window.removeEventListener('scroll', onScroll);
      if (frame) cancelAnimationFrame(frame);
    };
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

    <header class="topbar">
      <a class="wordmark" href="/">fond</a>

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
          class="iconbtn"
          onclick={() => theme.toggle()}
          aria-label={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
          title={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
        >
          {theme.current === 'dark' ? '☀' : '◐'}
        </button>
        <button
          type="button"
          class="account"
          onclick={() => (menuOpen = !menuOpen)}
          aria-expanded={menuOpen}
          aria-controls="account-menu"
          aria-label={t('nav.account')}
        >
          <span class="avatar" aria-hidden="true">
            {auth.user.displayName.charAt(0).toUpperCase()}
          </span>
        </button>
      </div>
      <div
        class="scroll-progress"
        aria-hidden="true"
        style="transform: scaleX({scrollProgress}); opacity: {scrollProgress > 0 ? 1 : 0}"
      ></div>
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
    padding: 0 var(--space-6);
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }

  .boot-fail-title {
    margin: 0;
    font-family: var(--font-mono);
    font-size: var(--fs-data);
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

  /* Shell: one bar on top. There is no sidebar, and no drawer. */
  .topbar {
    position: sticky;
    top: 0;
    z-index: 30;
    display: flex;
    align-items: center;
    gap: var(--space-6);
    height: 56px;
    flex: 0 0 56px;
    padding: 0 var(--space-6);
    background: var(--surface);
    border-bottom: 1px solid var(--line);
    user-select: none;
  }

  .wordmark {
    font-family: var(--font-mono);
    font-weight: 600;
    font-size: var(--fs-h3);
    letter-spacing: var(--tracking-heading);
    text-decoration: none;
    color: var(--text);
    flex-shrink: 0;
  }

  .tabs {
    display: flex;
    gap: 2px;
    align-self: stretch;
    min-width: 0;
  }

  .tabs a {
    display: flex;
    align-items: center;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    text-decoration: none;
    padding: 0 12px;
    border-bottom: 2px solid transparent;
    white-space: nowrap;
    transition:
      color var(--motion),
      border-color var(--motion);
  }

  .tabs a:hover {
    color: var(--text);
  }

  .tabs a[aria-current='page'] {
    color: var(--text);
    border-bottom-color: var(--accent);
  }

  .topright {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: var(--space-3);
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  /* The rail's rule, promoted to a page-level motif: how far down you are.
     Pinned to the topbar's own bottom edge, so it follows the bar's height
     instead of guessing 56px or 96px. */
  .scroll-progress {
    position: absolute;
    left: 0;
    right: 0;
    /* clears the topbar's own 1px bottom border */
    bottom: -3px;
    height: 2px;
    z-index: 1;
    background: var(--accent);
    transform-origin: 0 50%;
    pointer-events: none;
  }

  .iconbtn {
    width: 28px;
    height: 28px;
    min-height: 28px;
    padding: 0;
    border: 1px solid var(--control-line);
    border-radius: var(--radius-sm);
    background: var(--surface);
    color: var(--text-muted);
    font-size: var(--fs-data);
    cursor: pointer;
  }

  .iconbtn:hover {
    border-color: var(--text);
    color: var(--text);
  }

  .account {
    padding: 0;
    min-height: 28px;
    border: none;
    background: none;
    cursor: pointer;
  }

  .avatar {
    width: 28px;
    height: 28px;
    border-radius: var(--radius-sm);
    background: var(--text);
    color: var(--surface);
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    display: grid;
    place-items: center;
    letter-spacing: var(--tracking-data);
  }

  /* Content */
  .content {
    width: 100%;
    max-width: var(--measure);
    margin-inline: auto;
    padding: var(--space-5) var(--space-6) var(--space-6);
    min-width: 0;
  }

  .content.full {
    max-width: none;
    height: calc(100dvh - 56px);
    overflow: hidden;
    display: flex;
    flex-direction: column;
    padding: var(--space-4) var(--space-6) var(--space-5);
  }

  /* The skip link's own target. No rule here: the global :focus-visible ring is
     the only marker a keyboard user gets after the jump. */
  .content:focus {
    outline: 2px solid var(--focus);
    outline-offset: -2px;
  }

  /* Account menu: a small panel under the avatar. */
  .menu-backdrop {
    position: fixed;
    inset: 0;
    z-index: 40;
  }

  .account-menu {
    position: fixed;
    top: 60px;
    right: var(--space-6);
    z-index: 45;
    width: 15rem;
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    padding: var(--space-3);
    background: var(--surface);
    border: 1px solid var(--line-strong);
    border-radius: var(--radius-lg);
    box-shadow: 0 12px 32px rgba(0, 0, 0, 0.16);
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
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 2px;
    padding: 2px;
    background: var(--surface-2);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
  }

  .seg-btn {
    min-height: 28px;
    padding: 2px 6px;
    font-size: var(--fs-data);
    font-weight: 600;
    letter-spacing: var(--tracking-data);
    color: var(--text-muted);
    background: transparent;
    border: 1px solid transparent;
    border-radius: var(--radius-sm);
  }

  .seg-btn:hover {
    color: var(--text);
  }

  .seg-btn.active {
    color: var(--text);
    background: var(--surface);
    border-color: var(--line);
  }

  .menu-logout {
    min-height: 34px;
    font-size: var(--fs-data);
    font-weight: 500;
    color: var(--text-muted);
    background: transparent;
    border: 1px solid var(--line-strong);
  }

  .menu-logout:hover {
    color: var(--danger);
    border-color: var(--danger);
    background: var(--danger-soft);
  }

  /* 860px and below: the bar keeps the wordmark and the account, and the tabs
     move to their own row that scrolls sideways inside the bar only. */
  @media (max-width: 860px) {
    .topbar {
      flex-wrap: wrap;
      height: auto;
      flex: 0 0 auto;
      gap: 0;
      padding: 0 var(--space-4);
    }

    .wordmark {
      display: flex;
      align-items: center;
      height: 52px;
    }

    .topright {
      height: 52px;
    }

    .tabs {
      order: 3;
      flex-basis: 100%;
      align-self: stretch;
      overflow-x: auto;
      scrollbar-width: none;
      border-top: 1px solid var(--line);
    }

    .tabs::-webkit-scrollbar {
      display: none;
    }

    .tabs a {
      height: 44px;
      padding: 0 var(--space-3);
      border-bottom: 2px solid transparent;
    }

    .content {
      padding: var(--space-4) var(--space-4) var(--space-6);
    }

    .content.full {
      height: auto;
      min-height: calc(100dvh - 96px);
      overflow: visible;
      padding: var(--space-3) var(--space-4) var(--space-4);
    }

    .account-menu {
      top: 56px;
      right: var(--space-4);
      left: var(--space-4);
      width: auto;
    }
  }

  /* Both are 28px by design with a mouse, but the theme switch and the account
     button are the shell's only touch controls, and the account menu is the only
     way to Logout. A thumb gets 44px. Top level, not nested in the width query:
     a landscape tablet is coarse and wider than 860px. */
  @media (pointer: coarse) {
    .iconbtn,
    .account,
    .seg-btn,
    .menu-logout {
      min-height: 44px;
    }

    .iconbtn,
    .avatar {
      width: 44px;
      height: 44px;
    }
  }
</style>
