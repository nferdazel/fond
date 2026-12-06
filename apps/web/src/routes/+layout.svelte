<script lang="ts">
  import '../app.css';
  import '../frame.css';
  import { auth } from '$lib/auth.svelte';
  import { theme } from '$lib/theme.svelte';
  import { t } from '$lib/i18n.svelte';
  import { longDate } from '$lib/format';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { resolve } from '$app/paths';
  import { onMount } from 'svelte';
  import Toast from '$components/Toast.svelte';

  let { children } = $props();

  const nav = [
    { href: '/', key: 'nav.overview' },
    { href: '/work', key: 'nav.work' },
    { href: '/invoice', key: 'nav.billing' },
    { href: '/server', key: 'nav.server' }
  ] as const;

  const isLoginPage = $derived(page.url.pathname === '/login');

  const today = longDate();

  onMount(() => {
    // One palette for the whole app: the frame reads the same tokens, so a saved
    // dark preference now reaches every screen instead of only the CRUD pages.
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

  async function logout() {
    await auth.logout();
    await goto(resolve('/login'));
  }

  function isActive(href: string): boolean {
    const path = page.url.pathname;
    return href === '/' ? path === '/' : path === href || path.startsWith(href + '/');
  }

  /* A row menu is a <details>: it closes on its own summary, but not on Escape
     or on a click elsewhere. Both behaviours belong to the shell, so every
     page that uses `.rowmenu` gets them and no page repeats the code. */
  function onShellKeydown(e: KeyboardEvent) {
    if (e.key !== 'Escape') return;
    const open = document.querySelector<HTMLDetailsElement>('.rowmenu[open]');
    if (open) open.open = false;
  }

  function onShellClick(e: MouseEvent) {
    const target = e.target as Element | null;
    document.querySelectorAll<HTMLDetailsElement>('.rowmenu[open]').forEach((menu) => {
      if (!target || !menu.contains(target)) menu.open = false;
    });
  }
</script>

<svelte:window onkeydown={onShellKeydown} onclick={onShellClick} />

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
  <a class="skip-link" href="#konten">{t('nav.skip')}</a>

  <aside class="rail" aria-label={t('nav.mainLabel')}>
    <div class="rail__mark"><a href={resolve('/')}>{t('app.name')}</a></div>

    <nav aria-label={t('nav.mainLabel')}>
      {#each nav as item (item.href)}
        <a href={resolve(item.href)} aria-current={isActive(item.href) ? 'page' : undefined}>
          {t(item.key)}
        </a>
      {/each}
    </nav>

    <div class="rail__foot">
      <b>{today}</b>
      <span class="rail__who">{auth.user.displayName}</span>
      <div class="rail__actions">
        <button
          type="button"
          class="rail__action"
          onclick={() => theme.toggle()}
          aria-label={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
        >
          {theme.current === 'dark' ? t('theme.light') : t('theme.dark')}
        </button>
        <button type="button" class="rail__action" onclick={logout}>{t('nav.logout')}</button>
      </div>
    </div>
  </aside>

  <div class="main">
    <main id="konten" class="shell" tabindex="-1">{@render children()}</main>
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

  .shell:focus {
    outline: none;
  }
</style>
