import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte';
import { defineConfig } from 'vite';

type CspHash = `sha256-${string}`;

// SvelteKit hashes the inline scripts it generates, but not the ones written by
// hand in app.html, so the theme boot script is hashed here. Reading the file
// keeps the CSP correct after any app.html edit instead of a stale literal.
const appHtml = readFileSync(new URL('./src/app.html', import.meta.url), 'utf8');
const inlineScriptHashes: CspHash[] = [
  ...appHtml.matchAll(/<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/g)
].map((match) => `sha256-${createHash('sha256').update(match[1]).digest('base64')}` as CspHash);

// Production CSP, emitted as a <meta> tag in the built HTML. Kept out of the dev
// server, which adds its own inline scripts and an HMR websocket that a hash
// policy would block. `frame-ancestors` is header-only (browsers ignore it in
// <meta>), so Caddy carries it: see ops/caddy/Caddyfile.fond.example.
const csp = {
  mode: 'hash' as const,
  directives: {
    'default-src': ['self' as const],
    'script-src': ['self' as const, ...inlineScriptHashes],
    // Svelte style directives compile to inline style attributes.
    'style-src': ['self' as const, 'unsafe-inline' as const],
    'img-src': ['self' as const, 'data:' as const],
    'font-src': ['self' as const],
    'connect-src': ['self' as const],
    'object-src': ['none' as const],
    'base-uri': ['self' as const],
    'form-action': ['self' as const]
  }
};

export default defineConfig(({ command }) => ({
  plugins: [
    // SvelteKit 3 reads its config from here; svelte.config.js is no longer loaded.
    sveltekit({
      preprocess: vitePreprocess(),
      // Static: no Node server. The build output is files, served by Caddy.
      // SPA fallback keeps dynamic (CRUD) routes working without prerendering all.
      adapter: adapter({
        fallback: 'index.html'
      }),
      ...(command === 'build' && { csp }),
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
}));
