<script lang="ts">
  import { page } from '$app/state';
  import { t } from '$lib/i18n.svelte';

  // A missing page is not a system failure: 404 gets its own words.
  const notFound = $derived(page.status === 404);
</script>

<svelte:head>
  <title>{t('error.docTitle')}</title>
</svelte:head>

<div class="box">
  <h1>{notFound ? t('error.notFoundTitle') : t('error.title')}</h1>
  <p class="muted">
    {notFound ? t('error.notFoundBody') : t('error.body')}
    {#if !notFound && page.error?.message}
      <br /><span class="detail">{page.error.message}</span>
    {/if}
  </p>
  <div class="actions">
    <a class="btn-link" href="/">{t('error.backHome')}</a>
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
