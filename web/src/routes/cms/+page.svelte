<script lang="ts">
  import PageHeader from '$components/PageHeader.svelte';
</script>

<svelte:head>
  <title>Blog · fond</title>
</svelte:head>

<PageHeader title="Blog" />

<div class="empty">
  <p class="lead">Halaman blog belum dibangun.</p>
  <p class="muted">
    Rencananya: kelola artikel (markdown) yang dipublikasikan ke situs
    <code>qouver.com</code> lewat commit, sehingga situs tetap statis.
    Belum ada artikel yang bisa ditampilkan di sini.
  </p>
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
  code {
    font-family: var(--font-mono);
    background: var(--surface-2);
    padding: 0.05rem 0.3rem;
    border-radius: var(--radius-sm);
  }
</style>
