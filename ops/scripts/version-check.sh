#!/usr/bin/env sh
# Every manifest a release stamps must agree with VERSION.
#
# Why this exists: `apps/api/fond.nimble` was missing from the release hook, so it
# stayed at 0.1.0 while VERSION and `apps/web/package.json` reached 0.2.1. Nothing
# failed, and the API manifest only disagreed with the release it shipped in.
#
# Plain text, no toolchain, no network: it runs in the CI preflight job and in the
# local gate before either one pays for a build.
set -eu
cd "$(dirname "$0")/../.."

[ -f VERSION ] || { printf 'version-check: VERSION is missing\n' >&2; exit 1; }
want=$(tr -d ' \n\r' <VERSION)

fail=0
check() { # <file> <extracted version>
  if [ "$2" = "$want" ]; then
    printf '   ok: %s %s\n' "$1" "$2"
  else
    printf '   FAIL: %s declares %s, VERSION is %s\n' "$1" "${2:-<none>}" "$want" >&2
    fail=1
  fi
}

if [ -f apps/web/package.json ]; then
  check apps/web/package.json \
    "$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' apps/web/package.json | head -1)"
fi
if [ -f apps/api/fond.nimble ]; then
  check apps/api/fond.nimble \
    "$(sed -n 's/^version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' apps/api/fond.nimble | head -1)"
fi

exit "$fail"
