#!/usr/bin/env python3
"""Fail on Bash/Python comments outside the keep list and the allowlist.

Keep list: shebangs, shellcheck directives, vim/emacs modelines.
Everything else must appear in test/no-comments-allowlist as
path<TAB>reason<TAB>exact comment text, or the test fails naming file and line.
Comments are found with ast-grep (kind: comment); this script only reads its JSON.
"""

import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASH_PATHS = (
    "bootstrap.bash homelander.bash render.bash pi-settings.bash homelinker.bash "
    "machine.bash _core.bash mac-bootstrap.bash functions scripts test installers dev "
    "homelander/.bashrc homelander/.bash_profile homelander/.bash_logout"
).split()
PYTHON_PATHS = "dev scripts test .pi/skills".split()


def is_keep(text):
    return (
        text.startswith("#!")
        or "shellcheck" in text
        or re.match(r"#\s*(vim:|-\*-)", text)
    )


def scan(language, paths):
    rule = (
        f"id: find-comments\nlanguage: {language}\nrule:\n  kind: comment\n"
    )
    with tempfile.NamedTemporaryFile(
        "w", suffix=".yml", delete=False
    ) as handle:
        handle.write(rule)
        rule_path = handle.name
    try:
        proc = subprocess.run(
            ["ast-grep", "scan", "-r", rule_path, "--json=compact", *paths],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
    finally:
        os.unlink(rule_path)
    if proc.returncode != 0:
        print(proc.stderr.strip(), file=sys.stderr)
        sys.exit(1)
    return json.loads(proc.stdout or "[]")


def main():
    if subprocess.run(["which", "ast-grep"], capture_output=True).returncode:
        print("ast-grep not found on PATH", file=sys.stderr)
        return 1
    allowlist = set()
    allow_path = os.path.join(ROOT, "test", "no-comments-allowlist")
    with open(allow_path, encoding="utf-8") as handle:
        for line in handle:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t", 2)
            if len(parts) == 3:
                allowlist.add((parts[0], parts[2].strip()))
    failures = []
    used = set()
    for language, paths in (("Bash", BASH_PATHS), ("Python", PYTHON_PATHS)):
        for node in scan(language, paths):
            text = node["text"].strip()
            if is_keep(text):
                continue
            path = node["file"]
            if os.path.isabs(path):
                path = os.path.relpath(path, ROOT)
            if (path, text) in allowlist:
                used.add((path, text))
                continue
            failures.append(f"{path}:{node['range']['start']['line'] + 1}: {text}")
    if failures:
        print("Comments outside the keep list and allowlist:")
        print("\n".join(failures))
        print("Delete the comment, encode it in code, or allowlist it with a reason.")
        return 1
    stale = sorted(allowlist - used)
    if stale:
        print("Allowlist entries matching no comment (prune them):")
        print("\n".join(f"{path}: {text}" for path, text in stale))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
