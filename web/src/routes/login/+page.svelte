<script lang="ts">
  import { auth } from '$lib/auth.svelte';
  import { ApiError } from '$lib/api';
  import { t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';

  let username = $state('');
  let password = $state('');
  let displayName = $state('');
  let email = $state('');
  let error = $state('');
  let busy = $state(false);

  const isBootstrap = $derived(auth.needsBootstrap);

  async function submit(e: SubmitEvent) {
    e.preventDefault();
    error = '';
    busy = true;
    try {
      if (isBootstrap) {
        await auth.bootstrap(username, displayName, email, password);
      } else {
        await auth.login(username, password);
      }
      await goto('/');
    } catch (err) {
      error = err instanceof ApiError ? err.message : t('auth.error');
    } finally {
      busy = false;
    }
  }
</script>

<svelte:head>
  <title>{isBootstrap ? t('auth.setup') : t('auth.login')} · fond</title>
</svelte:head>

<div class="card">
  <div class="brand">fond</div>
  <h1>{isBootstrap ? t('auth.setup') : t('auth.login')}</h1>
  {#if isBootstrap}
    <p class="hint">{t('auth.setupHint')}</p>
  {:else if auth.expired}
    <p class="hint">{t('auth.expired')}</p>
  {/if}

  <form onsubmit={submit}>
    <label>
      <span>{t('auth.username')}</span>
      <input bind:value={username} autocomplete="username" required />
    </label>

    {#if isBootstrap}
      <label>
        <span>{t('auth.displayName')}</span>
        <input bind:value={displayName} required />
      </label>
      <label>
        <span>{t('auth.emailOptional')}</span>
        <input type="email" bind:value={email} />
      </label>
    {/if}

    <label>
      <span>{t('auth.password')}</span>
      <input
        type="password"
        bind:value={password}
        autocomplete={isBootstrap ? 'new-password' : 'current-password'}
        required
        minlength="8"
      />
    </label>

    {#if error}
      <p class="error" role="alert">{error}</p>
    {/if}

    <button class="primary" type="submit" disabled={busy}>
      {busy ? t('auth.processing') : isBootstrap ? t('auth.createOwner') : t('auth.signIn')}
    </button>
  </form>
</div>

<style>
  .card {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-6);
    margin-top: var(--space-6);
  }
  .brand {
    font-weight: 700;
    letter-spacing: -0.02em;
    margin-bottom: var(--space-4);
  }
  h1 {
    font-size: 1.3rem;
    margin-bottom: var(--space-1);
  }
  .hint {
    color: var(--text-muted);
    margin: 0 0 var(--space-4);
  }
  form {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    margin-top: var(--space-4);
  }
  label {
    display: flex;
    flex-direction: column;
    gap: var(--space-1);
    font-size: 0.85rem;
  }
  .error {
    margin: 0;
    color: var(--danger);
  }
</style>
