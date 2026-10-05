import adapter from '@sveltejs/adapter-static';
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte';

/** @type {import('@sveltejs/kit').Config} */
const config = {
  preprocess: vitePreprocess(),
  kit: {
    // Static: tidak ada server Node. Hasil build = file, diserve Caddy.
    // SPA fallback agar route dinamis (CRUD) tetap jalan tanpa prerender semua.
    adapter: adapter({
      fallback: 'index.html'
    }),
    alias: {
      // Komponen UI generik. `$lib` disediakan SvelteKit.
      $components: 'src/components'
    }
  }
};

export default config;
