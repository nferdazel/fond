<script lang="ts">
  import { auth } from '$lib/auth.svelte';
  import { ApiError } from '$lib/api';
  import { tick } from 'svelte';
  import { t } from '$lib/i18n.svelte';
  import { goto } from '$app/navigation';
  import { resolve } from '$app/paths';
  import { APP_VERSION } from '$lib/version';

  let username = $state('');
  let password = $state('');
  let displayName = $state('');
  let email = $state('');
  let totpCode = $state('');
  let totpInput = $state<HTMLInputElement | null>(null);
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
        await auth.login(username, password, totpCode);
      }
      await goto(resolve('/'));
    } catch (err) {
      if (err instanceof ApiError && err.message === 'totp required') {
        error = t('auth.totpRequired');
        await tick();
        totpInput?.focus();
      } else {
        error = err instanceof ApiError ? err.message : t('auth.error');
      }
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
          minlength={isBootstrap ? 12 : 8}
        />
      </label>

      {#if !isBootstrap}
        <label class="field-group">
          <span class="field-label">{t('auth.totp')}</span>
          <input
            class="field-input mono"
            bind:value={totpCode}
            bind:this={totpInput}
            inputmode="numeric"
            autocomplete="one-time-code"
            maxlength="6"
          />
        </label>
      {/if}

      <button class="primary submit-btn" type="submit" disabled={busy}>
        {busy ? t('auth.processing') : isBootstrap ? t('auth.createOwner') : t('auth.signIn')}
      </button>
    </form>
  </div>

  <div class="door-wall" aria-hidden="true">
    <div class="door-rule">
      <span class="door-dot" style="--d: 10px"></span>
      <span class="door-dot" style="--d: 18px"></span>
      <span class="door-dot accent" style="--d: 26px"></span>
      <span class="door-dot filled" style="--d: 34px"></span>
    </div>
    <p class="door-stamp">fond.qouver.com · v{APP_VERSION}</p>
  </div>
</div>

<style>
  /* A door in the left third, not a card in the middle: the app's own material
     fills the rest of the viewport. */
  .login-wrapper {
    display: grid;
    grid-template-columns: minmax(20rem, 32rem) 1fr;
    min-height: 100dvh;
    background: var(--canvas);
  }

  .login-column {
    display: flex;
    flex-direction: column;
    justify-content: center;
    min-width: 0;
    padding: 0 var(--space-6);
    background: var(--surface);
    border-right: 1px solid var(--line);
  }

  .login-column > * {
    width: 100%;
    max-width: 24rem;
  }

  /* The rail motif as a wall: one rule, four dots at the Overview diameters,
     nothing that needs data. */
  .door-wall {
    position: relative;
    overflow: hidden;
  }

  .door-rule {
    position: absolute;
    top: 38%;
    left: 0;
    right: var(--space-7);
    height: 2px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    background: var(--text-muted);
    opacity: 0.35;
  }

  .door-dot {
    display: block;
    flex: none;
    width: var(--d);
    height: var(--d);
    margin-left: calc(var(--d) / -2);
    border: 2px solid var(--text);
    border-radius: 50%;
    background: var(--canvas);
  }

  .door-dot:first-child {
    margin-left: 0;
  }

  .door-dot.accent {
    border-color: var(--text);
  }

  .door-dot.filled {
    background: var(--text);
  }

  .door-stamp {
    position: absolute;
    top: calc(38% + var(--space-5));
    right: var(--space-7);
    margin: 0;
    font-family: var(--font-mono);
    font-size: var(--fs-data);
    color: var(--text-muted);
    opacity: 0.55;
  }

  .wordmark {
    margin: 0;
    font-family: var(--fr-fd);
    font-weight: 400;
    font-size: clamp(40px, 6vw, var(--fr-t-display));
    line-height: 0.95;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: var(--text);
  }

  .wordmark-rule {
    width: 40px;
    height: 2px;
    margin: 12px 0 20px;
    background: var(--text);
  }

  .hint {
    margin: 0 0 var(--space-4);
    max-width: 30ch;
    color: var(--text-muted);
    font-size: var(--fs-data);
    line-height: var(--leading-body);
  }

  .alert-hint {
    color: var(--mark);
  }

  .error-row {
    display: flex;
    align-items: baseline;
    gap: var(--space-2);
    margin-bottom: var(--space-4);
    padding: var(--space-2) var(--space-3);
    border-left: 2px solid var(--mark);
    border-radius: var(--radius-sm);
    color: var(--mark);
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

  @media (max-width: 1024px) {
    .login-wrapper {
      grid-template-columns: minmax(20rem, 24rem) 1fr;
    }
  }

  /* Below 768px the door is the whole screen: no wall, and the form starts at
     the top so a phone keyboard never pushes it out of reach. */
  @media (max-width: 768px) {
    .login-wrapper {
      grid-template-columns: minmax(0, 1fr);
    }

    .login-column {
      justify-content: flex-start;
      padding: var(--space-4);
      padding-top: var(--space-7);
      border-right: 0;
    }

    .login-column > * {
      max-width: none;
    }

    .door-wall {
      display: none;
    }
  }
</style>
