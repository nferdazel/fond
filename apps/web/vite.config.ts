import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';

export default defineConfig({
  plugins: [sveltekit()],
  server: {
    proxy: {
      // dev: arahkan ke fond-api lokal
      '/api': 'http://127.0.0.1:8099'
    }
  },
  test: {
    include: ['src/**/*.{test,spec}.ts']
  }
});
