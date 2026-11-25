<script lang="ts">
  import { page } from '$app/state';
  import { resolve } from '$app/paths';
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
    <a class="btn-link" href={resolve('/')}>{t('error.backHome')}</a>
  </div>
</div>

<style>
  .box {
    max-width: 34rem;
    margin: var(--space-9) auto;
    padding: 0;
  }
  h1 {
    font-family: var(--font-serif);
    font-weight: 400;
    font-size: var(--fs-h2);
    margin: 0 0 var(--space-2);
    letter-spacing: var(--tracking-heading);
  }
  .muted {
    color: var(--text-muted);
    margin: 0 0 var(--space-4);
    font-size: var(--fs-data);
  }
  .detail {
    font-family: var(--font-mono);
    font-size: var(--fs-data);
  }
</style>
