<script lang="ts">
  import { onMount } from 'svelte';
  import { clientApi } from '$lib/clients';
  import { projectApi } from '$lib/projects';
  import { timeEntryApi } from '$lib/timeEntries';

  let counts = $state<{ clients: number; projects: number; minutes: number } | null>(null);
  let loading = $state(true);

  onMount(async () => {
    try {
      const [clients, projects, entries] = await Promise.all([
        clientApi.list(),
        projectApi.list(),
        timeEntryApi.list()
      ]);
      counts = {
        clients: clients.length,
        projects: projects.length,
        minutes: entries.reduce((sum, e) => sum + e.minutes, 0)
      };
    } catch {
      counts = null;
    } finally {
      loading = false;
    }
  });

  function fmtHours(min: number): string {
    const h = Math.floor(min / 60);
    const m = min % 60;
    if (h === 0) return `${m} menit`;
    if (m === 0) return `${h} jam`;
    return `${h} jam ${m} menit`;
  }
</script>

<svelte:head>
  <title>Ringkasan · fond</title>
</svelte:head>

<h1>Ringkasan</h1>

{#if loading}
  <p class="muted">Memuat…</p>
{:else if counts === null}
  <p class="muted">Ringkasan tidak tersedia saat ini.</p>
{:else}
  <dl class="stats">
    <div>
      <dt>Klien</dt>
      <dd>{counts.clients}</dd>
    </div>
    <div>
      <dt>Project</dt>
      <dd>{counts.projects}</dd>
    </div>
    <div>
      <dt>Waktu tercatat</dt>
      <dd>{fmtHours(counts.minutes)}</dd>
    </div>
  </dl>
{/if}

<style>
  h1 {
    font-size: var(--fs-title);
    margin-bottom: var(--space-5);
  }
  .muted {
    color: var(--text-muted);
  }
  .stats {
    margin: 0;
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(10rem, 1fr));
    gap: var(--space-3);
    max-width: 34rem;
  }
  .stats > div {
    background: var(--surface);
    border: 1px solid var(--line);
    border-radius: var(--radius-md);
    padding: var(--space-4);
  }
  dt {
    color: var(--text-muted);
    font-size: var(--fs-label);
    margin-bottom: var(--space-1);
  }
  dd {
    margin: 0;
    font-size: 1.4rem;
    font-weight: 650;
    font-variant-numeric: tabular-nums;
  }
</style>
