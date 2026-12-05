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

  // The two screens rebuilt in round 5 own the frame's shell (rail + panel rows).
  // Everything else keeps the quiet-product content column it already has.
  const isFramePage = $derived(page.url.pathname === '/' || page.url.pathname === '/server');

  const today = longDate();

  onMount(() => {
    // Legacy pages (work, invoice) still read the theme tokens in app.css. The
    // frame is paper-only and hardcodes its colours, so a saved dark preference
    // cannot leak into it.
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
</script>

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
        {#if !isFramePage}
          <button
            type="button"
            class="rail__action"
            onclick={() => theme.toggle()}
            aria-label={theme.current === 'dark' ? t('nav.themeLight') : t('nav.themeDark')}
          >
            {theme.current === 'dark' ? t('theme.light') : t('theme.dark')}
          </button>
        {/if}
        <button type="button" class="rail__action" onclick={logout}>{t('nav.logout')}</button>
      </div>
    </div>
  </aside>

  <div class="main">
    {#if isFramePage}
      <main id="konten" class="shell" tabindex="-1">{@render children()}</main>
    {:else}
      <main id="konten" class="legacy" tabindex="-1">{@render children()}</main>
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

  /* Pages outside the round-5 frame keep the quiet-product canvas, the centred
     measure and the 14px stack they were built against. */
  .legacy {
    min-height: 100dvh;
    background: var(--canvas);
    max-width: var(--measure);
    margin-inline: auto;
    padding: var(--space-5) var(--page-pad) var(--space-7);
  }

  .legacy:focus,
  .shell:focus {
    outline: none;
  }
</style>
