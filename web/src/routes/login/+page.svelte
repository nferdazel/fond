<script lang="ts">
  import { auth } from '$lib/auth.svelte';
  import { ApiError } from '$lib/api';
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
      error = err instanceof ApiError ? err.message : 'Terjadi kesalahan';
    } finally {
      busy = false;
    }
  }
</script>

<svelte:head>
  <title>{isBootstrap ? 'Setup' : 'Masuk'} · fond</title>
</svelte:head>

<div class="wrap">
  <form onsubmit={submit}>
    <h1>{isBootstrap ? 'Setup awal' : 'Masuk'}</h1>
    {#if isBootstrap}
      <p class="hint">Belum ada pengguna. Buat owner pertama.</p>
    {/if}

    <label>
      Username
      <input bind:value={username} autocomplete="username" required />
    </label>

    {#if isBootstrap}
      <label>
        Nama tampilan
        <input bind:value={displayName} required />
      </label>
      <label>
        Email <span class="opt">(opsional)</span>
        <input type="email" bind:value={email} />
      </label>
    {/if}

    <label>
      Password
      <input
        type="password"
        bind:value={password}
        autocomplete={isBootstrap ? 'new-password' : 'current-password'}
        required
        minlength="8"
      />
    </label>

    {#if error}
      <p class="error">{error}</p>
    {/if}

    <button type="submit" disabled={busy}>
      {busy ? 'Memproses…' : isBootstrap ? 'Buat owner' : 'Masuk'}
    </button>
  </form>
</div>

<style>
  .wrap {
    display: flex;
    justify-content: center;
    padding-top: 4rem;
  }
  form {
    width: 100%;
    max-width: 22rem;
    display: flex;
    flex-direction: column;
    gap: 0.85rem;
    background: #fff;
    padding: 1.75rem;
    border: 1px solid #e5e5e5;
    border-radius: 8px;
  }
  h1 {
    margin: 0 0 0.25rem;
    font-size: 1.35rem;
  }
  .hint {
    margin: 0;
    color: #666;
    font-size: 0.9rem;
  }
  label {
    display: flex;
    flex-direction: column;
    gap: 0.3rem;
    font-size: 0.9rem;
    color: #333;
  }
  .opt {
    color: #999;
  }
  input {
    padding: 0.5rem 0.6rem;
    border: 1px solid #ccc;
    border-radius: 5px;
    font-size: 0.95rem;
  }
  input:focus {
    outline: 2px solid #2563eb;
    outline-offset: 1px;
    border-color: #2563eb;
  }
  button {
    margin-top: 0.25rem;
    padding: 0.55rem;
    border: none;
    border-radius: 5px;
    background: #1a1a1a;
    color: #fff;
    font-size: 0.95rem;
    cursor: pointer;
  }
  button:disabled {
    opacity: 0.6;
    cursor: default;
  }
  .error {
    margin: 0;
    color: #b91c1c;
    font-size: 0.9rem;
  }
</style>
