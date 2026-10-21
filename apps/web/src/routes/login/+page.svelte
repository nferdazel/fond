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
  <div class="instrument-box">
    <div class="instrument-header">
      <div class="header-top">
        <span class="eyebrow">fond · {isBootstrap ? 'bootstrap' : 'terminal'}</span>
        <span class="status-indicator" aria-hidden="true">
          <span class="status-dot"></span>
          SYS.RDY
        </span>
      </div>
      <h1 class="headline">{isBootstrap ? t('auth.setup') : t('auth.login')}</h1>
      {#if isBootstrap}
        <p class="hint">{t('auth.setupHint')}</p>
      {:else if auth.expired}
        <p class="hint alert-hint">{t('auth.expired')}</p>
      {:else}
        <p class="hint">Precision operations workspace for freelance and server telemetry.</p>
      {/if}
    </div>

    {#if error}
      <div class="error-banner" role="alert">
        <span class="error-badge">ERR</span>
        <span class="error-text">{error}</span>
      </div>
    {/if}

    <form onsubmit={submit}>
      <label class="field-group">
        <span class="field-label">{t('auth.username')}</span>
        <input
          class="field-input"
          bind:value={username}
          autocomplete="username"
          required
          placeholder="admin"
        />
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
          placeholder="••••••••••••"
        />
      </label>

      <button class="primary submit-btn" type="submit" disabled={busy}>
        {busy ? t('auth.processing') : isBootstrap ? t('auth.createOwner') : t('auth.signIn')}
      </button>
    </form>

    <div class="instrument-footer">
      <span class="footer-meta mono">FOND INSTRUMENT // V3</span>
      <span class="footer-meta mono">PORT 5432 / 8080</span>
    </div>
  </div>
</div>

<style>
  .login-wrapper {
    display: flex;
    align-items: center;
    justify-content: center;
    min-height: calc(100dvh - var(--space-7));
    padding: var(--space-4) 0;
  }

  .instrument-box {
    width: 100%;
    background: var(--surface);
    border: 1px solid var(--line);
    border-top: 2px solid var(--accent);
    border-radius: var(--radius-md);
    padding: var(--space-6);
    box-shadow: 0 4px 20px rgba(0, 0, 0, 0.04);
  }

  .instrument-header {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
    margin-bottom: var(--space-5);
    padding-bottom: var(--space-4);
    border-bottom: 1px solid var(--line);
  }

  .header-top {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }

  .status-indicator {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-size: var(--fs-micro);
    font-family: var(--font-mono);
    font-weight: 700;
    color: var(--text-muted);
    letter-spacing: 0.05em;
  }

  .status-dot {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--ok);
  }

  .headline {
    font-size: 1.5rem;
    font-weight: 800;
    letter-spacing: -0.03em;
    color: var(--text);
    margin-top: 0.2rem;
  }

  .hint {
    color: var(--text-muted);
    font-size: 0.88rem;
    line-height: 1.45;
    margin: 0;
  }

  .alert-hint {
    color: var(--danger);
    font-weight: 600;
  }

  .error-banner {
    display: flex;
    align-items: center;
    gap: var(--space-2);
    margin-bottom: var(--space-4);
    padding: var(--space-3) var(--space-4);
    background: var(--danger-soft);
    border: 1px solid color-mix(in srgb, var(--danger) 40%, var(--line));
    border-radius: var(--radius-sm);
  }

  .error-badge {
    font-size: var(--fs-micro);
    font-family: var(--font-mono);
    font-weight: 700;
    color: var(--danger);
    background: var(--surface);
    border: 1px solid var(--danger);
    padding: 1px 4px;
    border-radius: 2px;
  }

  .error-text {
    font-size: var(--fs-small);
    color: var(--danger);
    font-weight: 500;
  }

  form {
    display: flex;
    flex-direction: column;
    gap: var(--space-4);
  }

  .field-group {
    display: flex;
    flex-direction: column;
    gap: var(--space-2);
  }

  .field-label {
    font-size: var(--fs-label);
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--text-muted);
  }

  .field-input {
    width: 100%;
    min-height: 42px;
    padding: 0.6rem 0.75rem;
    font-size: 0.95rem;
  }

  .submit-btn {
    width: 100%;
    min-height: 44px;
    margin-top: var(--space-2);
    font-size: 0.95rem;
    font-weight: 700;
    letter-spacing: 0.01em;
  }

  .instrument-footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin-top: var(--space-5);
    padding-top: var(--space-4);
    border-top: 1px solid var(--line);
  }

  .footer-meta {
    font-size: var(--fs-micro);
    color: var(--text-muted);
    letter-spacing: 0.05em;
  }
</style>
