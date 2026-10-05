<script lang="ts">
  import '../app.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/stores';
  import { onMount } from 'svelte';

  let { children } = $props();

  const nav = [
    { href: '/', label: 'Ringkasan', short: 'Ringkasan' },
    { href: '/freelance', label: 'Klien', short: 'Klien' },
    { href: '/project', label: 'Project', short: 'Project' },
    { href: '/waktu', label: 'Waktu', short: 'Waktu' },
    { href: '/invoice', label: 'Invoice', short: 'Invoice' },
    { href: '/keuangan', label: 'Keuangan', short: 'Keuangan' },
    { href: '/cms', label: 'Blog', short: 'Blog', soon: true },
    { href: '/server', label: 'Server', short: 'Server' }
  ];

  const isLoginPage = $derived($page.url.pathname === '/login');

  onMount(() => {
    theme.init();
    auth.init();
    auth.load();
  });

  $effect(() => {
    const path = $page.url.pathname;
    if (!auth.ready) return;
    const onLogin = path === '/login';
    if (!auth.user && !onLogin) {
      goto('/login');
    } else if (auth.user && onLogin) {
      goto('/');
    }
  });

  async function logout() {
    await auth.logout();
    await goto('/login');
  }

  function isActive(href: string): boolean {
    return $page.url.pathname === href;
  }
</script>

{#if !auth.ready}
  <div class="boot">Memuat…</div>
{:else if isLoginPage && !auth.user}
  <main class="guest">
    {@render children()}
  </main>
{:else if auth.user}
  <div class="shell">
    <header class="topbar">
      <div class="bar-inner">
        <span class="wordmark">fond</span>
        <nav class="desktop-nav" aria-label="Navigasi utama">
          {#each nav as item (item.href)}
            <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
              {item.label}{#if item.soon}<span class="soon">segera</span>{/if}
            </a>
          {/each}
        </nav>
        <div class="bar-end">
          <button
            class="icon-btn"
            onclick={() => theme.toggle()}
            aria-label={theme.current === 'dark' ? 'Ganti ke tema terang' : 'Ganti ke tema gelap'}
            title="Ganti tema"
          >
            {theme.current === 'dark' ? 'Terang' : 'Gelap'}
          </button>
          <span class="user">{auth.user.displayName}</span>
          <button class="icon-btn" onclick={logout}>Keluar</button>
        </div>
      </div>
    </header>

    <main class="content">
      {@render children()}
    </main>

    <nav class="bottom-nav" aria-label="Navigasi utama (mobile)">
      {#each nav as item (item.href)}
        <a href={item.href} aria-current={isActive(item.href) ? 'page' : undefined}>
          {item.short}{#if item.soon}<span class="soon">segera</span>{/if}
        </a>
      {/each}
    </nav>
  </div>
{/if}

<style>
  .boot {
    padding: var(--space-6);
    color: var(--text-muted);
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
    max-width: 72rem;
    margin: 0 auto;
    padding: var(--space-3) var(--space-4);
    display: flex;
    align-items: center;
    gap: var(--space-5);
  }
  .wordmark {
    font-weight: 700;
    letter-spacing: -0.02em;
    color: var(--text);
  }
  .desktop-nav {
    display: flex;
    gap: var(--space-4);
    flex: 1;
  }
  .desktop-nav a {
    color: var(--text-muted);
    text-decoration: none;
    padding: 0.2rem 0;
    border-bottom: 2px solid transparent;
    transition: color var(--motion);
  }
  .desktop-nav a:hover {
    color: var(--text);
  }
  .desktop-nav a[aria-current='page'] {
    color: var(--text);
    border-bottom-color: var(--accent);
  }
  .soon {
    margin-left: 0.3rem;
    font-size: 0.62rem;
    color: var(--text-muted);
    border: 1px solid var(--line);
    border-radius: var(--radius-sm);
    padding: 0 0.25rem;
    vertical-align: middle;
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
    max-width: 72rem;
    margin: 0 auto;
    padding: var(--space-5) var(--space-4);
  }

  .bottom-nav {
    display: none;
  }

  @media (max-width: 720px) {
    .desktop-nav {
      display: none;
    }
    .bar-inner {
      gap: var(--space-3);
    }
    .user {
      display: none;
    }
    .content {
      padding: var(--space-4) var(--space-3);
      /* ruang untuk bottom nav (R-03: nav tak menutup konten) */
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
      min-width: 4.5rem;
      padding: 0.5rem 0.4rem;
      text-align: center;
      font-size: 0.72rem;
      color: var(--text-muted);
      text-decoration: none;
    }
    .bottom-nav a[aria-current='page'] {
      color: var(--accent);
      font-weight: 600;
    }
  }
</style>
