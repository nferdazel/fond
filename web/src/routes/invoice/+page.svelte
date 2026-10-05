<script lang="ts">
  import PageHeader from '$components/PageHeader.svelte';
</script>

<svelte:head>
  <title>Invoice · fond</title>
</svelte:head>

<PageHeader title="Invoice" />

<div class="empty">
  <p class="lead">Halaman invoice belum dibangun.</p>
  <p class="muted">
    Rencananya: buat invoice dari catatan waktu terpilih, multi-mata-uang
    (IDR/USD, kurs dibekukan saat terbit), lalu ekspor PDF. Untuk sekarang belum
    ada data yang bisa ditampilkan di sini.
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
</style>
