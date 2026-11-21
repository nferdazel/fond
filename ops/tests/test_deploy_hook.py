#!/usr/bin/env python3
"""Local verification of the ops deploy hook in ops/scripts/deploy-vps.sh.

Spec: /Users/sachiel/.openmausbot/workloop/items/fond/2026-11-14-observability-platform/spec.md
AC-2.5 (start/ok/fail with app, ref, commit, exit code, duration_ms), AC-2.6 (the
hook can never fail a deploy), AC-2.7 (tag push posts nothing, exit 0).

What actually runs: the real script, unchanged except for the two path constants
LOG and APP_DIR that name /srv/qouver/apps/fond and therefore only exist on the
VPS. podman, systemctl, pnpm and flock are shell stubs placed first on PATH,
health is a local listener on 8099, and ingest is an in-process stub. qouver1 is
never touched.

    python3 ops/tests/test_deploy_hook.py [--keep]

Exit code is the number of failed checks.
"""

from __future__ import annotations

import argparse
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "ops" / "scripts" / "deploy-vps.sh"
BACKUP_SCRIPT = ROOT / "ops" / "scripts" / "backup-pre-deploy.sh"
TOKEN = "test-token-not-a-secret"
HEALTH_PORT = 8099
WEB_PORT = 8094

# The deploy script stopped trusting a bare `podman pull` exit code: it resolves the
# signed multi-arch index digest, compares the image revision label with the payload
# revision, and only then tags. A stub that exits 0 with no output therefore aborts
# every case at "tidak menyebut digest image index" — which is what this file did
# until 2026-11-21. These stubs answer the four questions the script actually asks.
DIGEST_INDEX = "sha256:" + "1" * 64
DIGEST_CHILD = "sha256:" + "2" * 64

STUBS = {
    "podman": f"""#!/usr/bin/env bash
echo "stub podman: $*" >&2
rev="${{STUB_IMAGE_REV:-}}"
# The script cd's into the monorepo before pulling — but not on the very first
# deploy, where it clones instead. Resolve the revision from whichever tree is
# there, then compare it the way the script compares the image label.
if [ -z "$rev" ]; then
  rev="$(git rev-parse HEAD 2>/dev/null || git -C ./monorepo rev-parse HEAD 2>/dev/null || echo deadbeef)"
fi
index="{DIGEST_INDEX}"
child="{DIGEST_CHILD}"
case "$1" in
  pull) exit 0 ;;
  manifest)
    # Real `podman manifest inspect` pretty-prints: the script takes the first
    # "mediaType" line as the top-level one and the digest list from the lines
    # below. Single-line JSON makes that sed read the child's mediaType as the
    # index's and the inspection returns nothing.
    cat <<JEOF
{{
    "schemaVersion": 2,
    "mediaType": "application/vnd.oci.image.index.v1+json",
    "manifests": [
        {{
            "mediaType": "application/vnd.oci.image.manifest.v1+json",
            "digest": "$child",
            "size": 1
        }}
    ]
}}
JEOF
    ;;
  image)
    case "$2" in
      exists) exit 0 ;;
      inspect)
        case "$*" in
          *RepoDigests*) printf 'ghcr.io/nferdazel/stub@%s\\nlocalhost/stub@%s\\n' "$index" "$index" ;;
          *) printf '%s\\n' "$index" ;;
        esac ;;
    esac
    ;;
  container)
    # A4: the health gate compares the running container's image with :local.
    # STUB_RUNNING_IMAGE lets a case report the old image — the state a restart
    # that silently failed leaves behind.
    case "$2" in
      inspect) printf '%s\\n' "${{STUB_RUNNING_IMAGE:-$index}}" ;;
    esac
    ;;
  inspect)
    case "$*" in
      *org.opencontainers.image.revision*) printf '%s' "$rev" ;;
      *RepoDigests*) printf 'ghcr.io/nferdazel/stub@%s\\nlocalhost/stub@%s\\n' "$index" "$index" ;;
      *) printf '%s' "$index" ;;
    esac
    ;;
  create) exit 0 ;;
  cp)
    # podman cp <ctr>:<path> <dest>/ — write one file so the tree is not empty.
    mkdir -p "$3" && echo '<html>stub</html>' > "$3/index.html" ;;
  exec)
    case "$*" in
      *pg_dump*)
        # A few hundred bytes with a table definition, so the pre-deploy validator
        # accepts it exactly as it accepts a real dump.
        printf 'PGDMP stub dump\\n'
        i=0; while [ "$i" -lt 60 ]; do printf 'row %s of the stub dump\\n' "$i"; i=$((i + 1)); done
        ;;
      *pg_restore*)
        cat > /dev/null 2>&1 || true
        printf '1; 0 0 TABLE public client fond\\n2; 0 0 TABLE DATA public client fond\\n'
        ;;
      *psql*) printf '17\\n' ;;
    esac
    ;;
esac
exit 0
""",
    "cosign": """#!/usr/bin/env bash
echo "stub cosign: $*" >&2
exit 0
""",
    "systemctl": """#!/usr/bin/env bash
echo "stub systemctl: $*"
case " $* " in *" is-active "*) echo active ;; esac
exit 0
""",
    "pnpm": """#!/usr/bin/env bash
echo "stub pnpm: $*"
for a in "$@"; do
  if [ "$a" = "build" ]; then
    mkdir -p apps/web/build
    echo '<html>stub</html>' > apps/web/build/index.html
  fi
done
exit 0
""",
    "flock": """#!/usr/bin/env bash
echo "stub flock: $*"
exit 0
""",
}


class OpsHandler(http.server.BaseHTTPRequestHandler):
    """Records every ingest call; answers the documented 200 envelope."""

    posts: list = []

    def do_POST(self):  # noqa: N802 (http.server API)
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            body = json.loads(raw or b"{}")
        except json.JSONDecodeError:
            body = {"_raw": raw.decode("utf-8", "replace")}
        self.posts.append(
            {
                "path": self.path,
                "authorization": self.headers.get("Authorization") or "",
                "content_type": self.headers.get("Content-Type") or "",
                "body": body,
            }
        )
        events = body.get("events") or []
        out = json.dumps(
            {"accepted": len(events), "duplicates": 0, "rejected": 0, "errors": []}
        ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *args):
        pass


class HealthHandler(http.server.BaseHTTPRequestHandler):
    # D1: `/q/health/live` is a static string, `/q/health/ready` runs `SELECT 1`.
    # Per-path codes let a case prove which one the deploy gate actually reads.
    live_status = 200
    ready_status = 200

    def do_GET(self):  # noqa: N802 (http.server API)
        code = self.ready_status if self.path.startswith("/q/health/ready") else self.live_status
        body = b"ok" if code == 200 else b"unhealthy"
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class WebHealthHandler(http.server.BaseHTTPRequestHandler):
    """`/healthz` on 8094, in the shape the deploy script parses.

    The script only calls the deploy a success when the web container names the
    revision that was just pulled — `{"rev":"<sha>","part":"web"}`. The revision
    comes from the sandbox's monorepo HEAD, the same value the podman stub puts
    in the image label.
    """

    sandbox: Path | None = None

    def do_GET(self):  # noqa: N802 (http.server API)
        rev = ""
        if self.sandbox is not None:
            head = subprocess.run(
                ["git", "-C", str(self.sandbox / "monorepo"), "rev-parse", "HEAD"],
                capture_output=True,
                text=True,
            )
            rev = head.stdout.strip() if head.returncode == 0 else ""
        # No spaces: the script parses `"rev":"<sha>"` with a sed, so the default
        # `json.dumps` spacing (`"rev": "abc"`) reads as an empty revision.
        out = json.dumps({"rev": rev, "part": "web"}, separators=(",", ":")).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *args):
        pass


def serve(handler, port):
    for attempt in range(10):
        try:
            srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
            break
        except OSError:
            if attempt == 9:
                raise SystemExit(f"cannot bind 127.0.0.1:{port} (in use?)")
            continue
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def patched_script(sandbox: Path) -> str:
    """Real script with LOG/APP_DIR pointed at the sandbox; nothing else changes."""
    out = []
    patched = []
    for line in SCRIPT.read_text().splitlines():
        if line.startswith("LOG="):
            line = f'LOG="{sandbox}/logs/deploy.log"'
            patched.append("LOG")
        elif line.startswith("APP_DIR="):
            line = f'APP_DIR="{sandbox}"'
            patched.append("APP_DIR")
        out.append(line)
    if patched != ["LOG", "APP_DIR"]:
        raise SystemExit(f"unexpected patch targets: {patched}")
    return "\n".join(out) + "\n"


def git(cwd: Path, *args: str) -> None:
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True)


def make_sandbox(sandbox: Path) -> None:
    if sandbox.exists():
        shutil.rmtree(sandbox)
    for name in ("logs", "scripts", "bin", "home"):
        (sandbox / name).mkdir(parents=True, exist_ok=True)

    for name, body in STUBS.items():
        stub = sandbox / "bin" / name
        stub.write_text(body)
        stub.chmod(0o755)

    deploy = sandbox / "scripts" / "deploy-vps.sh"
    deploy.write_text(patched_script(sandbox))
    deploy.chmod(0o755)

    bare = sandbox / "origin.git"
    seed = sandbox / "seed"
    # `-b main` on the bare repo too: without it the bare HEAD follows
    # init.defaultBranch, which is unset on a GitHub runner, so it points at
    # refs/heads/master while the seed pushes main. The clone then checks out
    # nothing and every case that reads a revision fails (7 red checks).
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(bare)], check=True)
    subprocess.run(["git", "init", "-q", "-b", "main", str(seed)], check=True)
    git(seed, "config", "user.name", "deploy-hook-test")
    git(seed, "config", "user.email", "deploy-hook-test@example.invalid")
    (seed / "apps" / "api").mkdir(parents=True)
    (seed / "apps" / "web").mkdir(parents=True)
    (seed / "ops" / "scripts").mkdir(parents=True)
    (seed / "apps" / "api" / "Dockerfile").write_text("FROM scratch\n")
    (seed / "apps" / "web" / "package.json").write_text('{"name":"fond-web"}\n')
    # The deploy script syncs every helper out of the repo and now aborts before
    # touching a container when the pre-deploy dump script is absent, so the seed
    # has to carry them the way the real repo does.
    shutil.copy2(deploy, seed / "ops" / "scripts" / "deploy-vps.sh")
    shutil.copy2(BACKUP_SCRIPT, seed / "ops" / "scripts" / "backup-pre-deploy.sh")
    (seed / "apps" / "api" / "db" / "migration").mkdir(parents=True, exist_ok=True)
    (seed / "apps" / "api" / "db" / "migration" / "V1__stub.sql").write_text("select 1;\n")
    git(seed, "add", "-A")
    git(seed, "commit", "-qm", "sandbox seed")
    git(seed, "remote", "add", "origin", str(bare))
    git(seed, "push", "-q", "origin", "main")


def run_deploy(sandbox: Path, ref: str, ops_url: str | None, timeout: int = 240, extra_env: dict | None = None):
    env = {**os.environ}
    env["PATH"] = f"{sandbox}/bin:" + env.get("PATH", "")
    env["HOME"] = str(sandbox / "home")
    env["FOND_GIT_URL"] = str(sandbox / "origin.git")
    env["FOND_OPS_TOKEN"] = TOKEN
    # The pre-deploy dump writes under /srv/qouver/backups by default; the sandbox
    # is the only writable tree here.
    env["FOND_BACKUP_ROOT"] = str(sandbox / "backups")
    env.pop("FOND_OPS_APP", None)
    if ops_url:
        env["FOND_OPS_URL"] = ops_url
    else:
        env.pop("FOND_OPS_URL", None)
    for key, value in (extra_env or {}).items():
        env[key] = value
    return subprocess.run(
        ["bash", str(sandbox / "scripts" / "deploy-vps.sh"), "fond", ref],
        env=env,
        cwd=str(sandbox),
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def events(posts):
    collected = []
    for post in posts:
        collected.extend(post["body"].get("events") or [])
    return collected


def kinds(posts):
    return [e.get("kind") for e in events(posts)]


def expect(cond, message, fails):
    if not cond:
        fails.append(message)


RECORDS: list = []


def record(case: str, ref: str, exit_code: int, posts: list, drops: int, health: str) -> None:
    RECORDS.append(
        {
            "case": case,
            "ref": ref,
            "health": health,
            "script_exit": exit_code,
            "http_posts": len(posts),
            "drop_lines": drops,
            "events": events(posts),
        }
    )


def count_drops(text: str) -> int:
    return len([ln for ln in text.splitlines() if "ops: event dropped" in ln])


def expect_only_paths_changed(sandbox: Path, fails):
    original = SCRIPT.read_text().splitlines()
    copy = (sandbox / "scripts" / "deploy-vps.sh").read_text().splitlines()
    if len(original) != len(copy):
        fails.append(f"patched script line count {len(copy)} != {len(original)}")
        return
    changed = {
        a.split("=", 1)[0]
        for a, b in zip(original, copy)
        if a != b
    }
    if changed != {"LOG", "APP_DIR"}:
        fails.append(f"patched script drifted beyond LOG/APP_DIR: {sorted(changed)}")


def expect_top_app(posts, app: str, fails, label: str):
    for event in events(posts):
        if event.get("app") != app:
            fails.append(
                f"{label}: {event.get('kind')} top-level app {event.get('app')!r} != {app!r}"
            )
        if (event.get("attrs") or {}).get("app") != app:
            fails.append(f"{label}: {event.get('kind')} attrs.app != {app!r}")


def expect_commit(posts, sandbox: Path, fails, label: str):
    head = subprocess.run(
        ["git", "-C", str(sandbox / "monorepo"), "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    for event in events(posts):
        attrs = event.get("attrs") or {}
        if attrs.get("commit") != head:
            fails.append(
                f"{label}: {event.get('kind')} commit {attrs.get('commit')!r} != HEAD {head!r}"
            )
        if not isinstance(event.get("duration_ms"), (int, float)):
            fails.append(f"{label}: {event.get('kind')} duration_ms not numeric")
        if attrs.get("exit_code") is None:
            fails.append(f"{label}: {event.get('kind')} has no attrs.exit_code")
        if attrs.get("ref") != "refs/heads/main":
            fails.append(f"{label}: {event.get('kind')} ref {attrs.get('ref')!r}")
        if not attrs.get("app"):
            fails.append(f"{label}: {event.get('kind')} has no attrs.app")


def expect_no_token_leak(sandbox: Path, proc, fails, label: str):
    log_path = sandbox / "logs" / "deploy.log"
    log_text = log_path.read_text() if log_path.exists() else ""
    for name, text in (("stdout", proc.stdout), ("stderr", proc.stderr), ("deploy.log", log_text)):
        if TOKEN in text:
            fails.append(f"{label}: token echoed in {name}")
        if "FOND_OPS_TOKEN" in text:
            fails.append(f"{label}: token variable name echoed in {name}")


def serve_health(sandbox: Path, live_status: int = 200, ready_status: int = 200):
    """The two listeners the deploy script polls: API 8099 and web 8094."""
    HealthHandler.live_status = live_status
    HealthHandler.ready_status = ready_status
    WebHealthHandler.sandbox = sandbox
    return serve(HealthHandler, HEALTH_PORT), serve(WebHealthHandler, WEB_PORT)


def case_main_ok(base: Path) -> list:
    fails = []
    sandbox = base / "ok"
    make_sandbox(sandbox)
    expect_only_paths_changed(sandbox, fails)

    health, web_health = serve_health(sandbox)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(sandbox, "refs/heads/main", ops_url)
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   main ref: exit={proc.returncode} posts={len(posts)} kinds={kinds(posts)}")
    record("main + health 200", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 0, f"main ref: exit {proc.returncode} != 0", fails)
    expect(kinds(posts) == ["deploy.start", "deploy.ok"], f"main ref: kinds {kinds(posts)}", fails)
    expect(len(posts) == 2, f"main ref: {len(posts)} HTTP posts, want 2", fails)
    for post in posts:
        expect(post["path"] == "/api/ops/events", f"main ref: path {post['path']}", fails)
        expect(
            post["authorization"] == f"Bearer {TOKEN}",
            f"main ref: auth header {post['authorization']!r}",
            fails,
        )
        expect(
            post["content_type"] == "application/json",
            f"main ref: content-type {post['content_type']!r}",
            fails,
        )
    expect_commit(posts, sandbox, fails, "main ref")
    expect_top_app(posts, "fond", fails, "main ref")
    ev = events(posts)
    if ev:
        expect(ev[0].get("severity") == "info", "deploy.start severity != info", fails)
        expect((ev[0].get("attrs") or {}).get("exit_code") == 0, "deploy.start exit_code != 0", fails)
        expect(ev[-1].get("attrs", {}).get("exit_code") == 0, "deploy.ok exit_code != 0", fails)
    expect("Deployment completed successfully" in proc.stdout, "main ref: no success line", fails)
    expect("ops: event dropped" not in proc.stdout, "main ref: unexpected drop line", fails)
    expect_no_token_leak(sandbox, proc, fails, "main ref")
    return fails


def case_health_fail(base: Path) -> list:
    fails = []
    sandbox = base / "fail"
    make_sandbox(sandbox)

    health, web_health = serve_health(sandbox, ready_status=500)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(sandbox, "refs/heads/main", ops_url)
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   health 500: exit={proc.returncode} posts={len(posts)} kinds={kinds(posts)}")
    record("main + health 500", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "500")
    expect(proc.returncode == 1, f"health 500: exit {proc.returncode} != 1", fails)
    expect(
        kinds(posts) == ["deploy.start", "deploy.fail"],
        f"health 500: kinds {kinds(posts)}",
        fails,
    )
    expect_commit(posts, sandbox, fails, "health 500")
    expect_top_app(posts, "fond", fails, "health 500")
    failed = [e for e in events(posts) if e.get("kind") == "deploy.fail"]
    if failed:
        expect(failed[0].get("severity") == "error", "deploy.fail severity != error", fails)
        expect(
            (failed[0].get("attrs") or {}).get("exit_code") == 1,
            "deploy.fail attrs.exit_code != 1",
            fails,
        )
    else:
        fails.append("health 500: no deploy.fail event")

    log_path = sandbox / "logs" / "deploy.log"
    log_text = log_path.read_text() if log_path.exists() else ""
    head = subprocess.run(
        ["git", "-C", str(sandbox / "monorepo"), "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    failure_lines = [ln for ln in log_text.splitlines() if "healthcheck gagal" in ln]
    if len(failure_lines) != 1:
        fails.append(f"health 500: {len(failure_lines)} healthcheck-failure lines in deploy.log")
    else:
        line = failure_lines[0]
        for needle in (head, "exit=1", "ref=refs/heads/main"):
            if needle not in line:
                fails.append(f"health 500: log line missing {needle!r}: {line}")
        if "[" not in line or "]" not in line:
            fails.append(f"health 500: log line has no timestamp: {line}")
    expect_no_token_leak(sandbox, proc, fails, "health 500")
    return fails


def case_tag_push(base: Path) -> list:
    fails = []
    sandbox = base / "tag"
    make_sandbox(sandbox)

    # No listeners: the ref guard exits before any probe. Starting them would only
    # make this case fail on a busy laptop for a reason it does not test.
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(sandbox, "refs/tags/v0.1.26", ops_url)
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()

    print(f"   tag push: exit={proc.returncode} posts={len(posts)}")
    record("tag push", "refs/tags/v0.1.26", proc.returncode, posts,
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 0, f"tag push: exit {proc.returncode} != 0", fails)
    expect(len(posts) == 0, f"tag push: {len(posts)} posts, want 0", fails)
    expect(not (sandbox / "monorepo").exists(), "tag push: script reached the git sync", fails)
    expect("skip:" in proc.stdout, "tag push: no skip line", fails)
    return fails


def case_unreachable(base: Path) -> list:
    fails = []
    sandbox = base / "unreachable"
    make_sandbox(sandbox)

    health, web_health = serve_health(sandbox)
    try:
        proc = run_deploy(sandbox, "refs/heads/main", "http://127.0.0.1:1")
    finally:
        web_health.shutdown()
        health.shutdown()

    print(f"   unreachable stub: exit={proc.returncode}")
    record("main + unreachable ingest", "refs/heads/main", proc.returncode, [],
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 0, f"unreachable stub: exit {proc.returncode} != 0", fails)
    expect("Deployment completed successfully" in proc.stdout, "unreachable: deploy did not finish", fails)
    drops = [ln for ln in proc.stdout.splitlines() if "ops: event dropped" in ln]
    expect(len(drops) == 1, f"unreachable: {len(drops)} drop lines, want 1", fails)
    log_path = sandbox / "logs" / "deploy.log"
    log_text = log_path.read_text() if log_path.exists() else ""
    log_drops = [ln for ln in log_text.splitlines() if "ops: event dropped" in ln]
    expect(len(log_drops) == 1, f"unreachable: {len(log_drops)} drop lines in deploy.log", fails)
    expect_no_token_leak(sandbox, proc, fails, "unreachable")
    return fails


def case_db_down(base: Path) -> list:
    """D1: the container listens but cannot reach Postgres.

    `/q/health/live` stays 200 for exactly this state (it is a static string), so
    the old gate called a database-less API "healthy". This case is the one that
    would have failed before 2026-11-21.
    """
    fails = []
    sandbox = base / "dbdown"
    make_sandbox(sandbox)

    health, web_health = serve_health(sandbox, live_status=200, ready_status=503)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(sandbox, "refs/heads/main", ops_url)
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   db down: exit={proc.returncode} kinds={kinds(posts)}")
    record("main + ready 503, live 200", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "ready=503")
    expect(proc.returncode == 1, f"db down: exit {proc.returncode} != 1", fails)
    expect(kinds(posts) == ["deploy.start", "deploy.fail"], f"db down: kinds {kinds(posts)}", fails)
    log_text = (sandbox / "logs" / "deploy.log").read_text() if (sandbox / "logs" / "deploy.log").exists() else ""
    expect("live=1 ready=0" in log_text, f"db down: failure line does not name which probe was red: {log_text[-300:]}", fails)
    expect_no_token_leak(sandbox, proc, fails, "db down")
    return fails


def case_dump_fails(base: Path) -> list:
    """D2: a deploy that ships a migration must not run when the dump failed.

    The stub answers `pg_restore --list` with a body that has no table definition,
    which is the validator's "dump tidak lengkap" path. Nothing may be restarted.
    """
    fails = []
    sandbox = base / "dumpfail"
    make_sandbox(sandbox)

    # Break the validator: the listing comes back with no TABLE lines at all.
    podman_stub = sandbox / "bin" / "podman"
    body = podman_stub.read_text().replace(
        "printf '1; 0 0 TABLE public client fond\\n2; 0 0 TABLE DATA public client fond\\n'",
        "printf '1; 0 0 SCHEMA public\\n'",
    )
    if body == podman_stub.read_text():
        fails.append("db dump fails: could not patch the pg_restore stub")
    podman_stub.write_text(body)

    health, web_health = serve_health(sandbox)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(sandbox, "refs/heads/main", ops_url)
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   dump fails: exit={proc.returncode} kinds={kinds(posts)}")
    record("main + unreadable pre-deploy dump", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 1, f"dump fails: exit {proc.returncode} != 1", fails)
    expect("pre-migration dump gagal" in proc.stdout, "dump fails: no abort line", fails)
    # The whole point: a failed dump stops the deploy before a container is touched.
    expect(
        "==> api: pulling" not in proc.stdout,
        "dump fails: the deploy pulled an image anyway",
        fails,
    )
    expect(
        "restart fond-api" not in proc.stdout,
        "dump fails: fond-api was restarted despite the failed dump",
        fails,
    )
    expect(
        not list((sandbox / "backups" / "pre-deploy").glob("*.dump")),
        "dump fails: the unreadable dump was left on disk",
        fails,
    )
    return fails


def case_missing_image(base: Path) -> list:
    """A3: a tag that never arrives is a failed deploy, not a quiet success.

    The old script logged "container lama dibiarkan", fell through to
    "Deployment completed successfully", wrote .deployed_rev and posted
    deploy.ok — so the next deploy diffed from a revision that was never
    installed and skipped the change for good.
    """
    fails = []
    sandbox = base / "noimage"
    make_sandbox(sandbox)

    podman_stub = sandbox / "bin" / "podman"
    body = podman_stub.read_text().replace(
        "pull) exit 0 ;;", 'pull) echo "Error: manifest unknown" >&2; exit 1 ;;'
    )
    if body == podman_stub.read_text():
        fails.append("missing image: could not patch the pull stub")
    podman_stub.write_text(body)

    health, web_health = serve_health(sandbox)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        # One attempt: the real window is 45 x 20s, and this case tests the
        # verdict after it expires, not the wait itself.
        proc = run_deploy(
            sandbox, "refs/heads/main", ops_url, extra_env={"IMAGE_WAIT_ATTEMPTS": "1"}
        )
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   missing image: exit={proc.returncode} kinds={kinds(posts)}")
    record("main + image never published", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 1, f"missing image: exit {proc.returncode} != 1", fails)
    expect(kinds(posts) == ["deploy.start", "deploy.fail"], f"missing image: kinds {kinds(posts)}", fails)
    expect(
        "Deployment completed successfully" not in proc.stdout,
        "missing image: script claimed a successful deploy",
        fails,
    )
    expect("deploy dibatalkan" in proc.stdout, "missing image: no abort line", fails)
    expect(
        not (sandbox / ".deployed_rev").exists(),
        "missing image: .deployed_rev advanced past a revision that never landed",
        fails,
    )
    expect_no_token_leak(sandbox, proc, fails, "missing image")
    return fails

def case_wrong_running_image(base: Path) -> list:
    """A4: ready 200 is not proof that the new image is what answers.

    The podman stub reports a different running image ID, which is the state a
    restart that silently kept the old container leaves behind. Web has checked
    its revision since 2026-11-16; the API half checked nothing.
    """
    fails = []
    sandbox = base / "wrongimage"
    make_sandbox(sandbox)

    health, web_health = serve_health(sandbox)
    OpsHandler.posts = []
    ops = serve(OpsHandler, 0)
    ops_url = f"http://127.0.0.1:{ops.server_address[1]}"
    try:
        proc = run_deploy(
            sandbox, "refs/heads/main", ops_url,
            extra_env={"STUB_RUNNING_IMAGE": "sha256:" + "3" * 64},
        )
        posts = list(OpsHandler.posts)
    finally:
        ops.shutdown()
        web_health.shutdown()
        health.shutdown()

    print(f"   wrong running image: exit={proc.returncode} kinds={kinds(posts)}")
    record("main + container still on the old image", "refs/heads/main", proc.returncode, posts,
           count_drops(proc.stdout), "200")
    expect(proc.returncode == 1, f"wrong image: exit {proc.returncode} != 1", fails)
    expect(kinds(posts) == ["deploy.start", "deploy.fail"], f"wrong image: kinds {kinds(posts)}", fails)
    expect("bukan :local" in proc.stdout, "wrong image: failure line does not name the mismatch", fails)
    expect(
        not (sandbox / ".deployed_rev").exists(),
        "wrong image: .deployed_rev advanced while the old container served",
        fails,
    )
    expect_no_token_leak(sandbox, proc, fails, "wrong image")
    return fails

CASES = (
    ("refs/heads/main + health 200 -> deploy.start, deploy.ok", case_main_ok),
    ("refs/heads/main + health 500 -> deploy.fail, exit 1", case_health_fail),
    ("refs/heads/main + ready 503 (DB down) -> deploy.fail, exit 1", case_db_down),
    ("refs/heads/main + unreadable pre-deploy dump -> abort before restart", case_dump_fails),
    ("refs/heads/main + image never published -> deploy.fail, no state write", case_missing_image),
    ("refs/heads/main + container on the old image -> deploy.fail, exit 1", case_wrong_running_image),
    ("refs/tags/v0.1.26 -> no post, exit 0", case_tag_push),
    ("FOND_OPS_URL unreachable -> exit 0, one drop line", case_unreachable),
)


def transcript(args) -> str:
    lines = [
        "# Deploy hook transcript — ops/scripts/deploy-vps.sh",
        "",
        f"- script: `{SCRIPT.relative_to(ROOT)}` (worktree, uncommitted)",
        f"- commit under test: {args.commit or 'working tree'}",
        "- runner: `python3 ops/tests/test_deploy_hook.py`",
        "- stubs: podman/systemctl/pnpm/flock on PATH, health on 127.0.0.1:8099,",
        "  ingest in-process; qouver1 not touched",
        "- patched copy differs from the repo script only in `LOG=` and `APP_DIR=`",
        "",
        "| case | ref | health | script exit | HTTP posts | kinds | exit_code | commit |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for rec in RECORDS:
        evs = rec["events"]
        exit_codes = sorted({(e.get("attrs") or {}).get("exit_code") for e in evs}, key=str)
        commits = sorted({(e.get("attrs") or {}).get("commit") or "-" for e in evs})
        lines.append(
            "| {case} | `{ref}` | {health} | {exit} | {posts} | {kinds} | {codes} | {commits} |".format(
                case=rec["case"],
                ref=rec["ref"],
                health=rec["health"],
                exit=rec["script_exit"],
                posts=rec["http_posts"],
                kinds=", ".join(k for k in (e.get("kind") for e in evs) if k) or "-",
                codes=", ".join(str(c) for c in exit_codes) or "-",
                commits=", ".join(commits) or "-",
            )
        )
    lines += ["", "## Bodies as the stub received them", ""]
    for rec in RECORDS:
        lines.append(f"### {rec['case']}")
        if not rec["events"]:
            lines.append("")
            lines.append("No HTTP body received.")
            lines.append("")
            continue
        lines.append("")
        lines.append("```json")
        lines.append(json.dumps({"events": rec["events"]}, indent=2))
        lines.append("```")
        lines.append("")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", action="store_true", help="keep the sandbox for inspection")
    parser.add_argument("--transcript", help="write the recorded cases to this path")
    parser.add_argument("--commit", help="commit sha for the transcript header")
    args = parser.parse_args()

    if not SCRIPT.exists():
        raise SystemExit(f"missing {SCRIPT}")

    base = Path(tempfile.mkdtemp(prefix="fond-deploy-hook-"))
    failures = []
    try:
        for title, case in CASES:
            print(f"== {title}")
            try:
                fails = case(base)
            except Exception as exc:  # noqa: BLE001 - report, do not abort the run
                fails = [f"{title}: {type(exc).__name__}: {exc}"]
            for fail in fails:
                print(f"   FAIL {fail}")
            failures.extend(fails)
            print(f"   {'PASS' if not fails else 'FAIL'}")
    finally:
        if args.keep:
            print(f"sandbox kept at {base}")
        else:
            shutil.rmtree(base, ignore_errors=True)

    if args.transcript:
        Path(args.transcript).write_text(transcript(args))
        print(f"transcript: {args.transcript}")

    print()
    if failures:
        print(f"RESULT: FAIL — {len(failures)} failed check(s)")
        return len(failures)
    print("RESULT: PASS — {n} cases, 0 failed checks".format(n=len(CASES)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
