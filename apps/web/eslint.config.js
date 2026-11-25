// Flat config (ESLint 10). Deliberately small: the three recommended sets plus a
// browser/node global split. Nothing type-checked here: typescript-eslint's
// type-aware rules need a program per file, which svelte-check already builds once
// per run. If a type-aware rule is ever needed, enable it through svelte-check's
// tsconfig rather than paying for a second program here.
import js from '@eslint/js';
import globals from 'globals';
import svelte from 'eslint-plugin-svelte';
import tseslint from 'typescript-eslint';

export default tseslint.config(
  {
    // Built output, generated types and the coverage report are not source.
    ignores: ['.svelte-kit/**', 'build/**', 'coverage/**', 'node_modules/**', 'static/**']
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  ...svelte.configs['flat/recommended'],
  {
    languageOptions: {
      ecmaVersion: 'latest',
      sourceType: 'module',
      globals: { ...globals.browser, ...globals.node }
    }
  },
  {
    // `_url` / `_init` are typed stubs in tests: the underscore is the convention.
    rules: {
      '@typescript-eslint/no-unused-vars': [
        'error',
        { argsIgnorePattern: '^_', varsIgnorePattern: '^_', caughtErrors: 'none' }
      ],
      // `catch {}` guards localStorage, which throws in private mode; there is
      // nothing to do with the error and logging it would be noise.
      'no-empty': ['error', { allowEmptyCatch: true }]
    }
  },
  {
    files: ['**/*.svelte'],
    languageOptions: {
      parserOptions: {
        // Svelte 5 components use runes; the svelte parser hands <script> to TS.
        parser: tseslint.parser
      }
    }
  },
  {
    // Runes modules (`*.svelte.ts`) are TS files the svelte parser owns; without
    // this the svelte parser reads them as plain JS and every `type` keyword is a
    // parse error.
    files: ['**/*.svelte.ts', '**/*.svelte.js'],
    languageOptions: {
      parserOptions: { parser: tseslint.parser }
    }
  }
);
