#!/usr/bin/env bash
# Ratchet format: hanya file yang baru/berubah relatif origin/main yang dicek.
# Tujuannya agar tidak mem-reformat seluruh repo dalam sekali perubahan.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! git rev-parse --verify --quiet origin/main >/dev/null; then
  echo "format: origin/main tidak ditemukan, lewati cek." >&2
  exit 0
fi

files=()
while IFS= read -r f; do
  files+=("$f")
done < <(
  git diff --name-only --relative --diff-filter=ACMR origin/main -- . \
    | grep -E '\.(ts|js|svelte|css|json)$' \
    | grep -vx 'package-lock.json' || true
)

if [ "${#files[@]}" -eq 0 ]; then
  echo "format: tidak ada file berubah."
  exit 0
fi

printf '%s\n' "${files[@]}"
npx prettier --check "${files[@]}"
