import { defineConfig, mergeConfig } from 'vitest/config';
import { svelteTesting } from '@testing-library/svelte/vite';
import viteConfig from './vite.config';

// Vitest memakai file ini alih-alih `vite.config.ts`, jadi plugin SvelteKit
// di-merge eksplisit. `jsdom` dipakai global agar komponen Svelte bisa dirender.
export default mergeConfig(
  viteConfig,
  defineConfig({
    plugins: [svelteTesting()],
    test: {
      environment: 'jsdom',
      include: ['src/**/*.{test,spec}.ts'],
      setupFiles: ['./src/vitest-setup.ts']
    }
  })
);
