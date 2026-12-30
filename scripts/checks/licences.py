#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
"""Fail unless every tracked source file carries both SPDX lines.

usage: licences.py [root]

Every tracked file must be in exactly one of two lists below. A file kind we
have not classified is an error, so a new kind cannot slip through unchecked.
"""
import os
import subprocess
import sys

# Kinds that must carry the two SPDX lines near the top.
SOURCE_SUFFIXES = {
    ".ex", ".exs", ".eex", ".heex", ".rs", ".sql", ".js", ".css", ".py", ".sh",
    ".yml", ".yaml", ".toml", ".html", ".txt",
}
SOURCE_NAMES = {
    "Makefile", "Dockerfile", ".formatter.exs", ".gitignore",
    ".gitattributes", ".dockerignore", ".sobelow-conf", "CODEOWNERS",
}

# Kinds that cannot carry a comment header, or are licence text or recorded output.
EXEMPT_SUFFIXES = {".md", ".png", ".mp4", ".json", ".lock", ".sha256"}
# .tool-versions is read by version managers that may not accept comments.
EXEMPT_NAMES = {"LICENSE", "NOTICE", ".tool-versions"}
EXEMPT_DIRS = ("docs/evidence/",)

HEAD_LINES = 10


def tracked_files(root):
    out = subprocess.run(
        ["git", "-C", root, "ls-files", "-z"],
        check=True, capture_output=True,
    ).stdout.decode()
    return [p for p in out.split("\0") if p]


def kind(path):
    name = os.path.basename(path)
    if name in EXEMPT_NAMES or path.startswith(EXEMPT_DIRS):
        return "exempt"
    if os.path.splitext(name)[1] in EXEMPT_SUFFIXES:
        return "exempt"
    if name in SOURCE_NAMES or os.path.splitext(name)[1] in SOURCE_SUFFIXES:
        return "source"
    return "unknown"


def problem(root, path):
    with open(os.path.join(root, path), encoding="utf-8", errors="replace") as f:
        head = [next(f, "") for _ in range(HEAD_LINES)]
    notice = [l for l in head if "SPDX-FileCopyrightText:" in l]
    ident = [l for l in head if "SPDX-License-Identifier:" in l]
    if not notice or not notice[0].split("SPDX-FileCopyrightText:", 1)[1].strip():
        return "missing SPDX-FileCopyrightText line"
    if not ident:
        return "missing SPDX-License-Identifier line"
    # A CSS comment ends with "*/" on the same line.
    found = ident[0].split("SPDX-License-Identifier:", 1)[1].strip().removesuffix("*/").strip()
    if found != "Apache-2.0":
        return "licence identifier is not Apache-2.0"
    return None


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    bad, checked, unknown = [], 0, []
    for path in tracked_files(root):
        k = kind(path)
        if k == "unknown":
            unknown.append(path)
        elif k == "source":
            checked += 1
            why = problem(root, path)
            if why:
                bad.append((path, why))
    for path in unknown:
        print(f"{path}: file kind not classified in licences.py")
    for path, why in bad:
        print(f"{path}: {why}")
    if checked == 0:
        print("licences: saw zero source files, refusing to pass")
        return 1
    if bad or unknown:
        return 1
    print(f"licences: {checked} source files ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
