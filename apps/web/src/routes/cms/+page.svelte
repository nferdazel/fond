<script lang="ts">
  import PageHeader from '$components/PageHeader.svelte';
  import { t } from '$lib/i18n.svelte';

  const columns = $derived([t('cms.colTitle'), t('cms.colLanguage'), t('cms.colUpdated')]);
</script>

<svelte:head>
  <title>{t('cms.title')} · fond</title>
</svelte:head>

<PageHeader eyebrow={t('cms.eyebrow')} title={t('cms.title')} />

<section class="sheet">
  <div class="sheet-head">
    <span class="sheet-label mono">{t('cms.sheet')}</span>
    <span class="sheet-count mono">0</span>
  </div>

  <div class="rows">
    <div class="row row-head mono">
      {#each columns as col (col)}
        <span>{col}</span>
      {/each}
    </div>
    {#each [0, 1, 2] as i (i)}
      <div class="row mono">
        <span class="dash">—</span>
        <span class="dash">—</span>
        <span class="dash">—</span>
      </div>
    {/each}
  </div>

  <p class="honest">{t('cms.nothing')}</p>
  <p class="honest muted">{t('cms.notScheduled')}</p>
</section>

<style>
  .sheet {
    max-width: 48rem;
  }

  .sheet-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: var(--space-3);
    padding-bottom: var(--space-2);
    border-bottom: 1px solid var(--line);
  }

  .sheet-label {
    font-size: var(--fs-micro);
    font-weight: 600;
    text-transform: uppercase;
    letter-spacing: 0.09em;
    color: var(--text-muted);
  }

  .sheet-count {
    font-size: var(--fs-small);
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
  }

  .rows {
    border: 0;
  }

  .row {
    display: grid;
    grid-template-columns: minmax(0, 2.2fr) minmax(0, 1fr) minmax(0, 1fr);
    gap: var(--space-3);
    align-items: baseline;
    padding: var(--space-2) 0;
    border-bottom: 1px solid var(--line);
    font-size: var(--fs-small);
    color: var(--text-muted);
  }

  .row-head {
    font-size: var(--fs-micro);
    text-transform: uppercase;
    letter-spacing: 0.09em;
    padding-top: var(--space-3);
  }

  .dash {
    color: var(--text-muted);
    font-variant-numeric: tabular-nums;
  }

  @media (max-width: 860px) {
    /* A short page made the shell's auto rows stretch, so the mobile header row
       grew to 240px and pushed the title down (S7 gate: /cms heading sat 188px
       below /work's). Filling the content row with viewport height keeps the
       header at 52px; 233px = 52 mobile header + 16 top pad + 80 bottom pad +
       85 page header and its margin, so a blank page fills exactly one viewport
       and does not scroll. */
    .sheet {
      min-height: calc(100dvh - 233px);
    }
  }

  .honest {
    margin: var(--space-4) 0 0;
    font-size: var(--fs-small);
    color: var(--text);
    max-width: 34rem;
  }

  .honest.muted {
    margin-top: var(--space-1);
    color: var(--text-muted);
  }
</style>
