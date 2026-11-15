import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte';
import { defineConfig } from 'vite';

export default defineConfig({
  plugins: [
    // SvelteKit 3 reads its config from here; svelte.config.js is no longer loaded.
    sveltekit({
      preprocess: vitePreprocess(),
      // Static: no Node server. The build output is files, served by Caddy.
      // SPA fallback keeps dynamic (CRUD) routes working without prerendering all.
      adapter: adapter({
        fallback: 'index.html'
      }),
      alias: {
        // SvelteKit 3 dropped `$lib`; keep the name so imports stay unchanged.
        $lib: 'src/lib',
        // Generic UI components.
        $components: 'src/components'
      }
    })
  ],
  server: {
    proxy: {
      // dev: arahkan ke fond-api lokal
      '/api': 'http://127.0.0.1:8099'
    }
  }
});
