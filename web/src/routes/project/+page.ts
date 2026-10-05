import { redirect } from '@sveltejs/kit';

// Halaman lama digabung ke /work; arahkan tautan lama.
export function load() {
  throw redirect(307, '/work');
}
