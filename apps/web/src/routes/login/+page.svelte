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

<div class="login-wrapper">
  <div class="login-column">
    {#if isBootstrap}
      <span class="band-label">{t('auth.setup')}</span>
    {/if}

    <h1 class="wordmark">fond</h1>
    <div class="wordmark-rule" aria-hidden="true"></div>

    {#if isBootstrap}
      <p class="hint">{t('auth.setupHint')}</p>
    {:else if auth.expired}
      <p class="hint alert-hint">{t('auth.expired')}</p>
    {:else}
      <p class="hint">{t('auth.subtitle')}</p>
    {/if}

    {#if error}
      <div class="error-row" role="alert">
        <span class="error-label mono">ERR</span>
        <span class="error-text">{error}</span>
      </div>
    {/if}

    <form onsubmit={submit}>
      <label class="field-group">
        <span class="field-label">{t('auth.username')}</span>
        <input class="field-input" bind:value={username} autocomplete="username" required />
      </label>

      {#if isBootstrap}
        <label class="field-group">
          <span class="field-label">{t('auth.displayName')}</span>
          <input class="field-input" bind:value={displayName} required placeholder="System Owner" />
        </label>
        <label class="field-group">
          <span class="field-label">{t('auth.emailOptional')}</span>
          <input
            class="field-input"
            type="email"
            bind:value={email}
            placeholder="owner@domain.tld"
          />
        </label>
      {/if}

      <label class="field-group">
        <span class="field-label">{t('auth.password')}</span>
        <input
          class="field-input mono"
          type="password"
          bind:value={password}
          autocomplete={isBootstrap ? 'new-password' : 'current-password'}
          required
          minlength="8"
        />
      </label>

      <button class="primary submit-btn" type="submit" disabled={busy}>
        {busy ? t('auth.processing') : isBootstrap ? t('auth.createOwner') : t('auth.signIn')}
      </button>
    </form>

    <p class="door-line">{t('auth.onlyDoor')}</p>
  </div>
</div>

<style>
  .login-wrapper {
    display: flex;
    align-items: center;
    justify-content: center;
    min-height: 100dvh;
    padding: var(--space-6) var(--space-4);
    background: var(--canvas);
  }

  /* Direction A: the sign-in door is a panel on the canvas, not a bare column. */
  .login-column {
    display: flex;
    flex-direction: column;
    width: 100%;
    max-width: 24rem;
    background: var(--surface);
    border: 1px solid var(--line-strong);
    border-radius: var(--radius-lg);
    padding: var(--space-5);
  }

  .wordmark {
    margin: 0;
    font-family: var(--font-mono);
    font-size: var(--fs-h2);
    font-weight: 600;
    line-height: 1.1;
    letter-spacing: var(--tracking-heading);
    color: var(--text);
  }

  .wordmark-rule {
    height: 0;
    margin: var(--space-3) 0 var(--space-4);
    border-top: 1px solid var(--line);
  }

  .hint {
    margin: 0 0 var(--space-4);
    color: var(--text-muted);
    font-size: var(--fs-data);
    line-height: 1.5;
  }

  .alert-hint {
    color: var(--danger);
  }

  .error-row {
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
    margin-bottom: var(--space-4);
    padding: var(--space-2) var(--space-3);
    border-left: 3px solid var(--danger);
    background: var(--danger-soft);
    border-radius: var(--radius-sm);
    color: var(--danger);
  }

  .error-label {
    font-size: var(--fs-data);
    font-weight: 500;
    letter-spacing: var(--tracking-data);
  }

  .error-text {
    font-size: var(--fs-data);
  }

  form {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
  }

  .field-group {
    display: flex;
    flex-direction: column;
    gap: 5px;
  }

  .field-label {
    font-size: var(--fs-data);
    color: var(--text-muted);
  }

  .field-input {
    width: 100%;
    min-height: 38px;
    padding: 0.5rem 0.625rem;
    font-size: var(--fs-body);
  }

  @media (pointer: coarse) {
    .field-input {
      min-height: 44px;
    }
  }

  .submit-btn {
    width: 100%;
    min-height: 38px;
    margin-top: var(--space-2);
    font-size: var(--fs-data);
    font-weight: 500;
  }

  .door-line {
    margin: var(--space-4) 0 0;
    font-size: var(--fs-data);
    color: var(--text-muted);
    text-align: center;
  }

  @media (max-width: 640px) {
    .login-wrapper {
      padding: var(--space-4);
    }

    .login-column {
      padding: var(--space-4);
    }
  }
</style>
