#!/usr/bin/env python3
"""Line coverage for apps/api, report only.

Nim compiles to C, so gcov counts C lines. `--lineDir:on` makes the compiler
emit `#line` directives back to the `.nim` source, and gcov follows them: the
report names `src/auth/bcrypt.nim`, not the generated C file. That is the whole
trick; without `--lineDir:on` every path here is a nimcache filename.

Usage (from apps/api):
    python3 tests/coverage.py <nimcache-dir> [more nimcache dirs...]

Prints per-file and total line coverage for apps/api/src. No threshold and no
non-zero exit on low coverage: F-12 asks for a baseline, not a gate, until the
numbers have been looked at a few times.
"""

import collections
import pathlib
import re
import subprocess
import sys

SRC_ROOT = pathlib.Path(__file__).resolve().parent.parent
LINE_RE = re.compile(r"^\s*([0-9]+|-|#####|=====):\s*([0-9]+):")


def gcda_sources(gcda: pathlib.Path, cache: pathlib.Path):
    """Yield (nim source path, covered lines, executable lines) per source."""
    proc = subprocess.run(
        ["gcov", "-t", "-o", str(cache), str(gcda)],
        cwd=SRC_ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise SystemExit(f"gcov failed on {gcda.name}: {proc.stderr.strip()[:300]}")

    source = None
    covered = total = 0
    for line in proc.stdout.splitlines():
        if "0:Source:" in line:
            if source is not None:
                yield source, covered, total
            source = line.split("0:Source:", 1)[1].strip()
            covered = total = 0
            continue
        match = LINE_RE.match(line)
        if not match or source is None:
            continue
        hits = match.group(1)
        if hits == "-":
            continue
        total += 1
        if hits.isdigit() and int(hits) > 0:
            covered += 1
    if source is not None:
        yield source, covered, total


def repo_relative(source: str):
    path = pathlib.Path(source)
    if not path.is_absolute():
        path = (SRC_ROOT / path).resolve()
    try:
        rel = str(path.relative_to(SRC_ROOT))
    except ValueError:
        return None  # stdlib or vendor, not this repo's own modules
    return rel if rel.startswith("src/") else None


def main(argv: list[str]) -> int:
    if not argv:
        print("usage: python3 tests/coverage.py <nimcache-dir> [...]", file=sys.stderr)
        return 2

    # One source can be reported once per gcda (inlined copies, several test
    # binaries). gcov lists the same executable lines each time, so the file's
    # line count is the maximum seen; a line covered in any run counts as covered.
    per_file: dict[str, tuple[int, int]] = collections.defaultdict(lambda: (0, 0))
    for raw in argv:
        cache = pathlib.Path(raw)
        for gcda in sorted(cache.glob("*.gcda")):
            for source, covered, total in gcda_sources(gcda, cache):
                rel = repo_relative(source)
                if rel is None:
                    continue
                prev_covered, prev_total = per_file[rel]
                per_file[rel] = (max(prev_covered, covered), max(prev_total, total))

    if not per_file:
        print("no coverage data; did the tests compile with --coverage?")
        return 1

    width = max(len(name) for name in per_file)
    for name in sorted(per_file, key=lambda n: -per_file[n][1]):
        covered, total = per_file[name]
        pct = 100.0 * covered / total if total else 0.0
        print(f"{name:<{width}}  {covered:5d}/{total:<5d} {pct:5.1f}%")

    covered = sum(c for c, _ in per_file.values())
    total = sum(t for _, t in per_file.values())
    pct = 100.0 * covered / total if total else 0.0
    print(f"{'TOTAL':<{width}}  {covered:5d}/{total:<5d} {pct:5.1f}%")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
