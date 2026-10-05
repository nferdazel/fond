<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { i18n, t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/stores';
  import { onMount } from 'svelte';
  import Toast from '$components/Toast.svelte';

  let { children } = $props();

  const nav = [
    { href: '/', key: 'nav.overview' },
    { href: '/freelance', key: 'nav.clients' },
    { href: '/project', key: 'nav.projects' },
    { href: '/waktu', key: 'nav.time' },
    { href: '/invoice', key: 'nav.invoices' },
    { href: '/server', key: 'nav.server' }
  ];

  const isLoginPage = $derived($page.url.pathname === '/login');

  onMount(() => {
    i18n.init();
    theme.init();
    auth.init();
    auth.load();
  });

  $effect(() => {
    const path = $page.url.pathname;
    if (!auth.ready) return;
    const onLogin = path === '/login';
    if (!auth.user && !onLogin) goto('/login');
    else if (auth.user && onLogin) goto('/');
  });

  async function logout() {
    await auth.logout();
    await goto('/login');
  }

  function isActive(href: string): boolean {
    return $page.url.pathname === href;
  }
</script>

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
    <header class="topbar">
      <div class="bar-inner">
        <a class="wordmark" href="/">fond</a>
        <nav class="desktop-nav" aria-label={t('nav.mainLabel')}>
          {#each nav as item (item.href)}
            <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
              {t(item.key)}
            </a>
          {/each}
        </nav>
        <div class="bar-end">
          <button
            class="icon-btn"
            onclick={() => i18n.toggle()}
            aria-label={i18n.locale === 'en' ? 'Bahasa: Indonesia' : 'Language: English'}
            title="Language"
          >
            {i18n.locale.toUpperCase()}
          </button>
          <button
            class="icon-btn"
            onclick={() => theme.toggle()}
            aria-label={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
            title={t('nav.theme')}
          >
            {theme.current === 'dark' ? '◐' : '◑'}
          </button>
          <span class="user">{auth.user.displayName}</span>
          <button class="icon-btn" onclick={logout}>{t('nav.logout')}</button>
        </div>
      </div>
    </header>

    <main id="konten" class="content" tabindex="-1">
      {@render children()}
    </main>

    <nav class="bottom-nav" aria-label={t('nav.mainLabel')}>
      {#each nav as item (item.href)}
        <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
          {t(item.key)}
        </a>
      {/each}
    </nav>
  </div>
  <Toast />
{/if}

<style>
  .boot {
    padding: var(--space-6);
  }
  .guest {
    max-width: 26rem;
    margin: 0 auto;
    padding: var(--space-6) var(--space-4);
  }

  .shell {
    min-height: 100dvh;
  }

  .topbar {
    position: sticky;
    top: 0;
    z-index: 20;
    background: var(--surface);
    border-bottom: 1px solid var(--line);
  }
  .bar-inner {
    max-width: 78rem;
    margin: 0 auto;
    padding: var(--space-3) var(--space-4);
    display: flex;
    align-items: center;
    gap: var(--space-5);
  }
  .wordmark {
    font-weight: 800;
    letter-spacing: -0.04em;
    font-size: 1.15rem;
    color: var(--text);
    text-decoration: none;
  }
  .desktop-nav {
    display: flex;
    gap: var(--space-4);
    flex: 1;
  }
  .desktop-nav a {
    color: var(--text-muted);
    text-decoration: none;
    padding: 0.25rem 0;
    border-bottom: 2px solid transparent;
    transition: color var(--motion);
    font-weight: 500;
  }
  .desktop-nav a:hover {
    color: var(--text);
  }
  .desktop-nav a[aria-current='page'] {
    color: var(--text);
    border-bottom-color: var(--accent);
  }
  .bar-end {
    display: flex;
    align-items: center;
    gap: var(--space-3);
  }
  .user {
    color: var(--text-muted);
    font-size: 0.875rem;
  }
  .icon-btn {
    min-height: 32px;
    padding: 0.25rem 0.55rem;
    font-size: 0.8rem;
    color: var(--text-muted);
  }

  .content {
    max-width: 78rem;
    margin: 0 auto;
    padding: var(--space-5) var(--space-4);
  }
  .content:focus {
    outline: none;
  }

  .bottom-nav {
    display: none;
  }

  @media (max-width: 720px) {
    .desktop-nav {
      display: none;
    }
    .user {
      display: none;
    }
    .content {
      padding: var(--space-4) var(--space-3);
      padding-bottom: calc(64px + env(safe-area-inset-bottom) + var(--space-4));
    }
    .bottom-nav {
      display: flex;
      position: fixed;
      inset: auto 0 0 0;
      z-index: 20;
      background: var(--surface);
      border-top: 1px solid var(--line);
      padding-bottom: env(safe-area-inset-bottom);
      overflow-x: auto;
    }
    .bottom-nav a {
      flex: 1 0 auto;
      min-width: 4rem;
      padding: 0.5rem 0.35rem;
      text-align: center;
      font-size: 0.7rem;
      color: var(--text-muted);
      text-decoration: none;
      font-weight: 500;
    }
    .bottom-nav a[aria-current='page'] {
      color: var(--accent);
      box-shadow: inset 0 2px 0 var(--accent);
    }
  }
</style>
