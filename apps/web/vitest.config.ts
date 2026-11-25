import { defineConfig, mergeConfig } from 'vitest/config';
import { svelteTesting } from '@testing-library/svelte/vite';
import viteConfig from './vite.config';

// Vitest memakai file ini alih-alih `vite.config.ts`, jadi plugin SvelteKit
// di-merge eksplisit. `vite.config.ts` berbentuk fungsi (CSP hanya saat build),
// jadi dipanggil dulu sebagai mode serve. `jsdom` dipakai global agar komponen
// Svelte bisa dirender.
const base =
  typeof viteConfig === 'function' ? viteConfig({ command: 'serve', mode: 'test' }) : viteConfig;

export default mergeConfig(
  base,
  defineConfig({
    plugins: [svelteTesting()],
    test: {
      environment: 'jsdom',
      include: ['src/**/*.{test,spec}.ts'],
      setupFiles: ['./src/vitest-setup.ts']
    }
  })
);
