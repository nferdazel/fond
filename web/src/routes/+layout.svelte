<script lang="ts">
  let { children } = $props();

  const nav = [
    { href: '/', label: 'Ringkasan' },
    { href: '/freelance', label: 'Freelance' },
    { href: '/invoice', label: 'Invoice' },
    { href: '/cms', label: 'Blog' },
    { href: '/server', label: 'Server' }
  ];
</script>

<header>
  <nav>
    <span class="brand">fond</span>
    {#each nav as item}
      <a href={item.href}>{item.label}</a>
    {/each}
  </nav>
</header>

<main>
  {@render children()}
</main>

<style>
  :global(body) {
    margin: 0;
    font-family: system-ui, -apple-system, "Segoe UI", sans-serif;
    color: #1a1a1a;
    background: #fafafa;
  }
  header {
    border-bottom: 1px solid #e5e5e5;
    background: #fff;
  }
  nav {
    max-width: 72rem;
    margin: 0 auto;
    padding: 0.9rem 1.5rem;
    display: flex;
    align-items: center;
    gap: 1.25rem;
  }
  .brand {
    font-weight: 700;
    margin-right: 0.5rem;
  }
  nav a {
    color: #444;
    text-decoration: none;
    font-size: 0.95rem;
  }
  nav a:hover {
    color: #000;
  }
  main {
    max-width: 72rem;
    margin: 0 auto;
    padding: 2rem 1.5rem;
  }
</style>
