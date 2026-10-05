<script lang="ts">
  import PageHeader from '$components/PageHeader.svelte';
  import { t } from '$lib/i18n.svelte';
</script>

<svelte:head>
  <title>{t('cms.title')} · fond</title>
</svelte:head>

<PageHeader title={t('cms.title')} />

<div class="empty">
  <p class="lead">{t('cms.lead')}</p>
  <p class="muted">{t('cms.body')}</p>
</div>

<style>
  .empty {
    background: var(--surface);
    border: 1px dashed var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-6);
    max-width: 42rem;
  }
  .lead {
    margin: 0 0 var(--space-2);
    font-weight: 600;
  }
  .muted {
    margin: 0;
    color: var(--text-muted);
  }
</style>
