<script lang="ts">
  import { page } from '$app/stores';
</script>

<svelte:head>
  <title>Kesalahan · fond</title>
</svelte:head>

<div class="box">
  <h1>Terjadi kesalahan</h1>
  <p class="muted">
    Halaman tidak bisa ditampilkan.
    {#if $page.error?.message}
      <br /><span class="detail">{$page.error.message}</span>
    {/if}
  </p>
  <div class="actions">
    <a class="btn-link" href="/">Kembali ke ringkasan</a>
  </div>
</div>

<style>
  .box {
    max-width: 34rem;
    margin: var(--space-6) auto;
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-6);
  }
  h1 {
    font-size: var(--fs-title);
    margin: 0 0 var(--space-2);
  }
  .muted {
    color: var(--text-muted);
    margin: 0 0 var(--space-4);
  }
  .detail {
    font-family: var(--font-mono);
    font-size: 0.8rem;
  }
</style>
