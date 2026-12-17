#!/usr/bin/env python3
"""deployord1 guard: Terraform registers ECS revisions; only the deploy jobs roll them.

A merge to `main` used to start the API and worker rollouts inside
`terraform-prod`'s apply, before `run-migrator` ran. On #152's deploy (run
49880293074) the new API task took traffic at 20:15:55Z and the migration
finished by 20:16:26Z. The fix has two halves, and each is useless alone:

  R1  every `aws_ecs_service` in terraform/ ignores `task_definition`
      (`lifecycle { ignore_changes = [task_definition] }`), so the apply
      registers a revision without deploying it;
  R2  every `aws ecs update-service` in .github/workflows/ and bin/ passes
      `--task-definition`. Without it, `--force-new-deployment` restarts the
      revision the service already runs, so with R1 alone new code never
      ships, and every deploy job stays green.

Missing R1 is the original bug (new code before its migration). Missing R2 is
the silent one (green CI, old code in prod). This fails on either.

Scope: R2 reads the deploy paths, i.e. workflow files and bin/ scripts. A
manual `update-service --force-new-deployment` in docs is a restart of the
running revision, which is what it should do, so docs are not read.

Coverage is asserted, not assumed: finding no service or no update-service
call exits 2, because a check that matched nothing would otherwise pass.

Usage:
  python3 tools/ecs-rollout-order-check.py [--root DIR]
  python3 tools/ecs-rollout-order-check.py --self-test

Exit: 0 pass, 1 violation, 2 nothing found to check (or self-test harness
error).
"""

from __future__ import annotations

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SERVICE_RE = re.compile(r'resource\s+"aws_ecs_service"\s+"([^"]+)"\s*\{')
UPDATE_RE = re.compile(r"\baws\s+ecs\s+update-service\b")
TASKDEF_FLAG_RE = re.compile(r"--task-definition(?:\s+|=)(\"[^\"]*\"|'[^']*'|\S+)")


def strip_hcl_comments(text: str) -> str:
    """Drop #, // and /* */ comments, leaving strings alone. Newlines kept."""
    out, i, n = [], 0, len(text)
    in_str = False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
        elif c == "#" or text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            chunk = text[i : (n if end < 0 else end + 2)]
            out.append("\n" * chunk.count("\n"))
            i = n if end < 0 else end + 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def block_at(text: str, open_brace: int) -> str:
    """The text of the brace-balanced block whose `{` is at open_brace."""
    depth, i, in_str = 0, open_brace, False
    while i < len(text):
        c = text[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_str = False
        elif c == '"':
            in_str = True
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace : i + 1]
        i += 1
    raise ValueError("unbalanced braces")


def ignores_task_definition(block: str) -> bool:
    for m in re.finditer(r"\blifecycle\s*\{", block):
        life = block_at(block, m.end() - 1)
        for ig in re.finditer(r"\bignore_changes\s*=\s*\[([^\]]*)\]", life):
            if "task_definition" in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", ig.group(1)):
                return True
    return False


def check_services(root: Path) -> tuple[list[str], list[str]]:
    """Returns (services found, violations)."""
    found, bad = [], []
    for tf in sorted((root / "terraform").rglob("*.tf")):
        if ".terraform" in tf.parts:
            continue
        text = strip_hcl_comments(tf.read_text())
        for m in SERVICE_RE.finditer(text):
            name = f"aws_ecs_service.{m.group(1)}"
            line = text.count("\n", 0, m.start()) + 1
            where = f"{tf.relative_to(root)}:{line}"
            found.append(f"{where} {name}")
            if not ignores_task_definition(block_at(text, m.end() - 1)):
                bad.append(
                    f"{where}: {name} has no `lifecycle {{ ignore_changes = "
                    f"[task_definition] }}`, so `terraform apply` rolls it onto "
                    f"new code before run-migrator (R1)"
                )
    return found, bad


def logical_commands(text: str) -> list[tuple[int, int, str]]:
    """(first line, last line, joined text) for each backslash-continued line."""
    out, lines, i = [], text.splitlines(), 0
    while i < len(lines):
        start, parts = i, [lines[i]]
        while lines[i].rstrip().endswith("\\") and i + 1 < len(lines):
            i += 1
            parts.append(lines[i])
        out.append((start + 1, i + 1, " ".join(p.rstrip().rstrip("\\") for p in parts)))
        i += 1
    return out


def deploy_files(root: Path) -> list[Path]:
    wf = root / ".github" / "workflows"
    files = sorted(list(wf.glob("*.yml")) + list(wf.glob("*.yaml"))) if wf.is_dir() else []
    b = root / "bin"
    if b.is_dir():
        files += sorted(p for p in b.iterdir() if p.is_file())
    return files


def check_updates(root: Path) -> tuple[list[str], list[str]]:
    found, bad = [], []
    for f in deploy_files(root):
        try:
            text = f.read_text()
        except UnicodeDecodeError:
            continue
        for first, _last, cmd in logical_commands(text):
            if cmd.lstrip().startswith("#") or not UPDATE_RE.search(cmd):
                continue
            where = f"{f.relative_to(root)}:{first}"
            found.append(where)
            if not TASKDEF_FLAG_RE.search(cmd):
                bad.append(
                    f"{where}: `aws ecs update-service` without --task-definition "
                    f"restarts the revision the service already runs; with "
                    f"ignore_changes in place it never ships new code (R2)"
                )
    return found, bad


def run_check(root: Path, quiet: bool = False) -> int:
    services, bad_s = check_services(root)
    updates, bad_u = check_updates(root)
    say = (lambda *_: None) if quiet else print
    if not services or not updates:
        print(
            f"COVERAGE FAIL: found {len(services)} aws_ecs_service block(s) and "
            f"{len(updates)} `aws ecs update-service` call(s) under {root}; "
            f"a check that sees nothing cannot pass",
            file=sys.stderr,
        )
        return 2
    for v in bad_s + bad_u:
        print(f"FAIL {v}", file=sys.stderr)
    if bad_s or bad_u:
        return 1
    say(f"ok: {len(services)} ECS service(s) ignore task_definition:")
    for s in services:
        say(f"  {s}")
    say(f"ok: {len(updates)} update-service call(s) pass --task-definition:")
    for u in updates:
        say(f"  {u}")
    return 0


# ── self-test: the live tree passes, and each half removed fails ──────────


def mirror(root: Path, dest: Path) -> None:
    for sub in ("terraform", ".github/workflows", "bin"):
        src = root / sub
        if src.is_dir():
            shutil.copytree(
                src, dest / sub, ignore=shutil.ignore_patterns(".terraform", "*.tfstate*")
            )


def drop_ignore_changes(dest: Path) -> int:
    """Main's shape: services follow their task definitions in Terraform."""
    n = 0
    for tf in (dest / "terraform").rglob("*.tf"):
        text = tf.read_text()
        new, k = re.subn(r"ignore_changes\s*=\s*\[\s*task_definition\s*\]", "", text)
        if k:
            tf.write_text(new)
            n += k
    return n


def drop_task_definition_flag(dest: Path) -> int:
    """The incomplete fix: ignore_changes kept, --task-definition removed."""
    n = 0
    for f in deploy_files(dest):
        try:
            lines = f.read_text().splitlines(keepends=True)
        except UnicodeDecodeError:
            continue
        changed = False
        for first, last, cmd in logical_commands("".join(lines)):
            if cmd.lstrip().startswith("#") or not UPDATE_RE.search(cmd):
                continue
            for k in range(first - 1, last):
                new, c = re.subn(r"--task-definition(?:\s+|=)(\"[^\"]*\"|'[^']*'|\S+)\s*", "", lines[k])
                if c:
                    lines[k], n, changed = new, n + c, True
        if changed:
            f.write_text("".join(lines))
    return n


def self_test(root: Path) -> int:
    me = Path(__file__).resolve()
    fails = 0

    def run(tree: Path) -> tuple[int, str]:
        p = subprocess.run(
            [sys.executable, str(me), "--root", str(tree)], capture_output=True, text=True
        )
        return p.returncode, p.stdout + p.stderr

    def expect(label: str, tree: Path, code: int, must_name: list[str]) -> None:
        nonlocal fails
        got, out = run(tree)
        missing = [s for s in must_name if s not in out]
        if got != code or missing:
            fails += 1
            print(f"SELF-TEST FAIL [{label}]: exit {got} (want {code}); not named: {missing}")
            print("  " + out.replace("\n", "\n  "))
        else:
            print(f"self-test ok [{label}]: exit {got}, names {must_name}")

    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)

        live = t / "live"
        mirror(root, live)
        expect("live tree passes", live, 0, ["aws_ecs_service.api", "aws_ecs_service.worker"])

        main_shape = t / "main_shape"
        mirror(root, main_shape)
        k = drop_ignore_changes(main_shape)
        if k < 2:
            print(f"SELF-TEST FAIL [main shape]: removed {k} ignore_changes, want >= 2 (api, worker)")
            fails += 1
        expect(
            f"without ignore_changes ({k} removed): the original bug",
            main_shape,
            1,
            ["aws_ecs_service.api", "aws_ecs_service.worker", "(R1)"],
        )

        incomplete = t / "incomplete"
        mirror(root, incomplete)
        k = drop_task_definition_flag(incomplete)
        if k < 4:
            print(f"SELF-TEST FAIL [incomplete]: removed {k} --task-definition flags, want >= 4")
            fails += 1
        expect(
            f"without --task-definition ({k} removed): ships nothing",
            incomplete,
            1,
            [".github/workflows/ci.yml:", ".github/workflows/force-deploy.yml:", "bin/prod-deploy:", "(R2)"],
        )

        empty = t / "empty"
        empty.mkdir()
        expect("empty tree is a coverage failure, not a pass", empty, 2, ["COVERAGE FAIL"])

    if fails:
        print(f"SELF-TEST: {fails} case(s) failed")
        return 2
    print("SELF-TEST: all cases pass")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    if a.self_test:
        return self_test(a.root)
    return run_check(a.root)


if __name__ == "__main__":
    sys.exit(main())
