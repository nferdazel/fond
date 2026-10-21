<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { i18n, t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { onMount } from 'svelte';
  import Toast from '$components/Toast.svelte';

  let { children } = $props();

  const nav = [
    { href: '/', key: 'nav.overview' },
    { href: '/work', key: 'nav.work' },
    { href: '/invoice', key: 'nav.billing' },
    { href: '/server', key: 'nav.server' }
  ];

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

  async function logout() {
    await auth.logout();
    await goto('/login');
  }

  function isActive(href: string): boolean {
    return page.url.pathname === href;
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
    <aside class="sidebar">
      <div class="brand-row">
        <a class="wordmark" href="/">fond</a>
      </div>
      <nav class="side-nav" aria-label={t('nav.mainLabel')}>
        {#each nav as item (item.href)}
          <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
            {t(item.key)}
          </a>
        {/each}
      </nav>
      <div class="side-foot">
        <span class="user" title={auth.user.username}>{auth.user.displayName}</span>
        <div class="side-actions">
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
            {theme.current === 'dark' ? 'Light' : 'Dark'}
          </button>
          <button class="icon-btn" onclick={logout}>{t('nav.logout')}</button>
        </div>
      </div>
    </aside>

    <main id="konten" class="content" class:full={page.url.pathname === '/server'} tabindex="-1">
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

  /* Shell: sidebar + konten FULL WIDTH (tanpa max-width). */
  .shell {
    display: grid;
    grid-template-columns: 14rem 1fr;
    min-height: 100dvh;
  }

  .sidebar {
    position: sticky;
    top: 0;
    align-self: start;
    height: 100dvh;
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
    padding: var(--space-4) var(--space-3);
    background: var(--surface);
    border-right: 1px solid var(--line);
  }
  .brand-row {
    padding: 0 var(--space-2);
  }
  .wordmark {
    font-weight: 800;
    letter-spacing: -0.04em;
    font-size: 1.2rem;
    color: var(--text);
    text-decoration: none;
  }
  .side-nav {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .side-nav a {
    color: var(--text-muted);
    text-decoration: none;
    font-weight: 500;
    padding: 0.5rem 0.6rem;
    border-radius: var(--radius-sm);
    border-left: 3px solid transparent;
    transition: color var(--motion);
  }
  .side-nav a:hover {
    color: var(--text);
    background: var(--surface-2);
  }
  .side-nav a[aria-current='page'] {
    color: var(--text);
    border-left-color: var(--accent);
    background: var(--surface-2);
  }
  .side-foot {
    margin-top: auto;
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    padding: 0 var(--space-2);
  }
  .user {
    color: var(--text-muted);
    font-size: 0.85rem;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .side-actions {
    display: flex;
    flex-wrap: wrap;
    gap: var(--space-2);
  }
  .icon-btn {
    min-height: 30px;
    padding: 0.2rem 0.5rem;
    font-size: 0.78rem;
    color: var(--text-muted);
  }

  /* Konten full width. Scroll normal pada dokumen. */
  .content {
    padding: var(--space-5) var(--space-6);
    min-width: 0;
  }
  /* Halaman yang mengisi tinggi layar (mis. Server): kunci ke viewport. */
  .content.full {
    height: 100dvh;
    overflow: hidden;
    display: flex;
    flex-direction: column;
  }
  .content:focus {
    outline: none;
  }

  .bottom-nav {
    display: none;
  }

  /* Mobile: sidebar hilang, bottom nav muncul. */
  @media (max-width: 860px) {
    .shell {
      grid-template-columns: 1fr;
    }
    .sidebar {
      display: none;
    }
    .content {
      padding: var(--space-4) var(--space-3);
      padding-bottom: calc(64px + env(safe-area-inset-bottom) + var(--space-4));
    }
    .content.full {
      height: auto;
      min-height: 100dvh;
      overflow: visible;
    }
    .bottom-nav {
      display: flex;
      position: fixed;
      inset: auto 0 0 0;
      z-index: 20;
      background: var(--surface);
      border-top: 1px solid var(--line);
      padding-bottom: env(safe-area-inset-bottom);
    }
    .bottom-nav a {
      flex: 1;
      min-height: 44px;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      padding: 0.5rem 0.35rem;
      text-align: center;
      font-size: 0.72rem;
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
