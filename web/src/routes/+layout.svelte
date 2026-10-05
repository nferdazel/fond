<script lang="ts">
  import { auth } from '$lib/auth.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/stores';
  import { onMount } from 'svelte';

  let { children } = $props();

  const nav = [
    { href: '/', label: 'Ringkasan' },
    { href: '/freelance', label: 'Klien' },
    { href: '/project', label: 'Project' },
    { href: '/waktu', label: 'Waktu' },
    { href: '/invoice', label: 'Invoice' },
    { href: '/cms', label: 'Blog' },
    { href: '/server', label: 'Server' }
  ];

  onMount(() => {
    auth.load();
  });

  // Guard: saat auth siap atau path berubah. Idempoten, jadi aman dari loop.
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
</script>

{#if auth.ready && (auth.user || $page.url.pathname === '/login')}
  <header>
    <nav>
      {#if auth.user}
        <span class="brand">fond</span>
        {#each nav as item}
          <a href={item.href} class:active={$page.url.pathname === item.href}>{item.label}</a>
        {/each}
        <span class="spacer"></span>
        <span class="user">{auth.user.displayName}</span>
        <button class="logout" onclick={logout}>Keluar</button>
      {:else}
        <span class="brand">fond</span>
      {/if}
    </nav>
  </header>
{/if}

<main>
  {#if !auth.ready}
    <p class="loading">Memuat…</p>
  {:else}
    {@render children()}
  {/if}
</main>

<style>
  :global(body) {
    margin: 0;
    font-family: system-ui, -apple-system, "Segoe UI", sans-serif;
    color: #1a1a1a;
    background: #fafafa;
  }
  header {
    border-bottom: 1px solid #e5e5e5;
    background: #fff;
  }
  nav {
    max-width: 72rem;
    margin: 0 auto;
    padding: 0.9rem 1.5rem;
    display: flex;
    align-items: center;
    gap: 1.25rem;
  }
  .brand {
    font-weight: 700;
    margin-right: 0.5rem;
  }
  nav a {
    color: #444;
    text-decoration: none;
    font-size: 0.95rem;
  }
  nav a:hover,
  nav a.active {
    color: #000;
  }
  nav a.active {
    font-weight: 600;
  }
  .spacer {
    flex: 1;
  }
  .user {
    font-size: 0.9rem;
    color: #555;
  }
  .logout {
    background: none;
    border: 1px solid #ccc;
    border-radius: 5px;
    padding: 0.25rem 0.6rem;
    font-size: 0.85rem;
    cursor: pointer;
  }
  .logout:hover {
    border-color: #999;
  }
  main {
    max-width: 72rem;
    margin: 0 auto;
    padding: 2rem 1.5rem;
  }
  .loading {
    color: #777;
  }
</style>
