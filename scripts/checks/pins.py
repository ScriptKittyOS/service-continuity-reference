# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Fail when a build input is not pinned to an exact, checkable version.

Usage: python3 scripts/checks/pins.py [root]
Prints file:line for each problem and exits 1. Exits 0 only when everything
was pinned and at least one workflow and one image were actually looked at.
"""
import re
import sys
from pathlib import Path

HEX40 = re.compile(r"^[0-9a-f]{40}$")
DIGEST = re.compile(r"@sha256:[0-9a-f]{64}\b")
TOOL_VERSION = re.compile(r"^\d+(\.\d+)+(-otp-\d+)?$")
RUST_VERSION = re.compile(r"^\d+\.\d+\.\d+$")


def lines_of(path):
    """Yield (line number, text without comments) for non-empty lines."""
    for number, raw in enumerate(path.read_text().splitlines(), 1):
        text = re.sub(r"(^|\s)#.*$", "", raw).strip()
        if text:
            yield number, text


def values_of(key, text):
    """Values of a YAML key on one line, in block style or inside { }, quoted or not."""
    return re.findall(rf"(?:^|[-{{,]\s*)['\"]?{key}['\"]?\s*:\s*['\"]?([^'\"\s,}}]+)", text)


def check_workflows(root, problems):
    """Workflows, and composite actions too: both can pull in outside code."""
    files = sorted((root / ".github/workflows").glob("*.y*ml"))
    actions = sorted((root / ".github").rglob("action.y*ml"))
    for path in files + actions:
        for number, text in lines_of(path):
            for target in values_of("uses", text):
                if target.startswith("./"):
                    continue
                if target.startswith("docker://"):
                    if not DIGEST.search(target):
                        problems.append((path, number, f"docker:// without @sha256 digest: {target}"))
                elif not HEX40.match(target.partition("@")[2]):
                    problems.append((path, number, f"uses is not a 40-hex commit id: {target}"))
    return files


def image_references(path):
    """Yield (line number, image) for compose image: lines and Dockerfile FROM lines."""
    stages = set()
    for number, text in lines_of(path):
        if path.name.startswith("Dockerfile"):
            match = re.match(r"^FROM\s+(?:--\S+\s+)*(\S+)(?:\s+AS\s+(\S+))?", text, re.I)
            if match:
                if match.group(1) != "scratch" and match.group(1) not in stages:
                    yield number, match.group(1)
                if match.group(2):
                    stages.add(match.group(2))
        else:
            for image in values_of("image", text):
                yield number, image


def check_images(root, problems):
    found = 0
    skipped = {"deps", "_build", ".git", "node_modules", "bad_examples"}
    for path in sorted(root.rglob("*")):
        relative = path.relative_to(root)
        if not path.is_file() or skipped & set(relative.parts[:-1]):
            continue
        name = path.name
        is_compose = re.match(r"^(docker-)?compose.*\.ya?ml$", name)
        is_workflow = relative.parts[:2] == (".github", "workflows") and name.endswith((".yml", ".yaml"))
        if not (is_compose or is_workflow or name.startswith("Dockerfile")):
            continue
        for number, image in image_references(path):
            found += 1
            if not DIGEST.search(image):
                problems.append((path, number, f"image has no @sha256 digest: {image}"))
    return found


def check_toolchain(root, problems):
    tool = root / ".tool-versions"
    if not tool.is_file():
        problems.append((tool, 1, "missing"))
    else:
        names = {text.split()[0] for _, text in lines_of(tool)}
        for name in ("erlang", "elixir"):
            if name not in names:
                problems.append((tool, 1, f"no version for {name}"))
        for number, text in lines_of(tool):
            parts = text.split()
            if len(parts) != 2 or not TOOL_VERSION.match(parts[1]):
                problems.append((tool, number, f"not an exact version: {text}"))
    rust = root / "rust-toolchain.toml"
    if not rust.is_file():
        problems.append((rust, 1, "missing"))
        return
    seen = False
    for number, text in lines_of(rust):
        match = re.match(r"^channel\s*=\s*\"([^\"]*)\"", text)
        if match:
            seen = True
            if not RUST_VERSION.match(match.group(1)):
                problems.append((rust, number, f"channel is not an exact version: {match.group(1)}"))
    if not seen:
        problems.append((rust, 1, "no channel line"))


def check_lock(root, problems):
    lock = root / "mix.lock"
    if not lock.is_file():
        problems.append((lock, 1, "missing"))
        return
    entry = re.compile(r'^"[^"]+":\s*\{(.*)\},?$')
    entries = 0
    for number, text in lines_of(lock):
        if text in ("%{", "}"):
            continue
        entries += 1
        match = entry.match(text)
        body = match.group(1) if match else ""
        sums = re.findall(r'"([0-9a-f]{64})"', body)
        if not body.startswith(":hex,") or '"hexpm"' not in body or len(sums) < 2:
            problems.append((lock, number, "entry is not a :hex package with inner and outer checksums"))
    if not entries:
        problems.append((lock, 1, "no packages found; a check that saw nothing cannot pass"))


# A Mix build tool fetched from the network must carry its own checksum.
FETCH = re.compile(r"mix\s+(local\.hex|local\.rebar|archive\.install)\b")
SHA512 = re.compile(r"--sha512\s+[0-9a-f]{128}\b")


def check_build_tools(root, problems):
    paths = sorted((root / ".github").rglob("*.y*ml")) if (root / ".github").is_dir() else []
    paths += sorted((root / "scripts").glob("*.sh")) if (root / "scripts").is_dir() else []
    paths += [p for p in (root / "Makefile", root / "README.md") if p.is_file()]
    for path in paths:
        lines = path.read_text(encoding="utf-8").splitlines()
        for i, text in enumerate(lines):
            if not FETCH.search(text) or text.lstrip().startswith("#"):
                continue
            # The command may continue over lines ending in a backslash.
            command, j = text, i
            while command.rstrip().endswith("\\") and j + 1 < len(lines):
                j += 1
                command = command.rstrip()[:-1] + " " + lines[j]
            if not SHA512.search(command):
                problems.append((path, i + 1, f"build tool fetched without --sha512: {text.strip()}"))


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    problems = []
    workflows = check_workflows(root, problems)
    images = check_images(root, problems)
    check_toolchain(root, problems)
    check_lock(root, problems)
    check_build_tools(root, problems)
    if not workflows:
        problems.append((root / ".github/workflows", 1, "no workflows found; a check that saw nothing cannot pass"))
    if not images:
        problems.append((root, 1, "no images found; a check that saw nothing cannot pass"))
    for path, number, why in problems:
        print(f"{path.relative_to(root) if path.is_relative_to(root) else path}:{number}: {why}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
