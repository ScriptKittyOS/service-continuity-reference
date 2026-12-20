# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Write a CycloneDX 1.6 bill of materials to artifacts/sbom.cdx.json.

Inputs: mix.lock, mix.exs, deps/*/hex_metadata.config, .tool-versions,
rust-toolchain.toml and compose.yaml. There is no clock and no random value,
so the same inputs always give the same bytes.
Usage: python3 scripts/sbom.py [root]
"""
import hashlib
import json
import re
import sys
import uuid
from pathlib import Path

KNOWN_LICENCES = {"Apache-2.0", "MIT", "BSD-2-Clause", "BSD-3-Clause", "ISC", "MPL-2.0", "0BSD", "LGPL-2.1-only", "LGPL-3.0-only", "GPL-3.0-only"}


def read_lock(root):
    """Return {name: (version, outer checksum, [dependency names])}."""
    packages = {}
    pattern = re.compile(r'^\s*"([^"]+)":\s*\{:hex,\s*:\w+,\s*"([^"]+)",\s*"[0-9a-f]{64}",.*"hexpm",\s*"([0-9a-f]{64})"\},?\s*$')
    for line in (root / "mix.lock").read_text().splitlines():
        match = pattern.match(line)
        if match:
            # An optional dependency is only installed when the project itself asks
            # for it, so it is not an edge of the package that lists it.
            deps = re.findall(r"\{:(\w+),\s*\"[^\"]*\",\s*\[[^\]]*optional: false\]\}", line)
            packages[match.group(1)] = (match.group(2), match.group(3), deps)
        elif line.strip() not in ("", "%{", "}"):
            sys.exit(f"mix.lock has an entry this script cannot read: {line[:80]}")
    if not packages:
        sys.exit("mix.lock lists no packages")
    return packages


def direct_deps(root):
    """Return {name: True if used outside dev/test} from the deps list in mix.exs."""
    result = {}
    for match in re.finditer(r"\{:(\w+),([^{}]*)\}", (root / "mix.exs").read_text()):
        only = re.search(r"only:\s*(\[[^\]]*\]|:\w+)", match.group(2))
        result[match.group(1)] = only is None or ":prod" in only.group(1)
    return result


def needed_in_production(direct, packages):
    """Every package reachable from a direct dependency that is used in prod."""
    seen, todo = set(), [name for name, used in direct.items() if used]
    while todo:
        name = todo.pop()
        if name in seen or name not in packages:
            continue
        seen.add(name)
        todo.extend(packages[name][2])
    return seen


def licences(root, name):
    path = root / "deps" / name / "hex_metadata.config"
    if not path.is_file():
        return []
    match = re.search(r'\{<<"licenses">>,\s*\[(.*?)\]\}\.', path.read_text(), re.S)
    names = re.findall(r'<<"([^"]+)">>', match.group(1)) if match else []
    return [{"license": {"id": n} if n in KNOWN_LICENCES else {"name": n}} for n in names]


def tool_versions(root):
    return dict(line.split()[:2] for line in (root / ".tool-versions").read_text().splitlines() if line.strip() and not line.startswith("#"))


def platform(name, version, purl_name):
    purl = f"pkg:generic/{purl_name}@{version}"
    return {"type": "platform", "bom-ref": purl, "name": name, "version": version, "purl": purl}


def database_image(root):
    match = re.search(r"image:\s*(\S+?):(\S+?)@sha256:([0-9a-f]{64})", (root / "compose.yaml").read_text())
    if not match:
        sys.exit("compose.yaml has no image pinned by digest")
    name, tag, digest = match.groups()
    purl = f"pkg:oci/{name}@sha256%3A{digest}?repository_url=docker.io/library/{name}&tag={tag}"
    return {"type": "container", "bom-ref": purl, "name": name, "version": tag, "purl": purl,
            "hashes": [{"alg": "SHA-256", "content": digest}]}


def build(root):
    packages = read_lock(root)
    needed = needed_in_production(direct_deps(root), packages)
    components = []
    for name in sorted(packages):
        version, checksum, _ = packages[name]
        purl = f"pkg:hex/{name}@{version}"
        item = {"type": "library", "bom-ref": purl, "name": name, "version": version, "purl": purl,
                "hashes": [{"alg": "SHA-256", "content": checksum}]}
        if licences(root, name):
            item["licenses"] = licences(root, name)
        if name not in needed:
            item["scope"] = "excluded"
        components.append(item)

    versions = tool_versions(root)
    rust = re.search(r'channel\s*=\s*"([^"]+)"', (root / "rust-toolchain.toml").read_text()).group(1)
    components += [
        platform("erlang", versions["erlang"], "erlang"),
        platform("elixir", versions["elixir"], "elixir"),
        platform("rust", rust, "rust"),
        database_image(root),
    ]
    app_version = re.search(r'version:\s*"([^"]+)"', (root / "mix.exs").read_text()).group(1)
    app = {"type": "application", "bom-ref": "service_continuity", "name": "service_continuity", "version": app_version}
    bom = {
        "bomFormat": "CycloneDX",
        "specVersion": "1.6",
        "version": 1,
        "metadata": {"component": app},
        "components": components,
        "dependencies": [
            {"ref": f"pkg:hex/{n}@{packages[n][0]}", "dependsOn": [f"pkg:hex/{d}@{packages[d][0]}" for d in sorted(packages[n][2]) if d in packages]}
            for n in sorted(packages)
        ],
    }
    # The serial number comes from the content, so it is stable and not random.
    digest = hashlib.sha256(json.dumps(bom, sort_keys=True).encode()).digest()
    bom["serialNumber"] = "urn:uuid:" + str(uuid.UUID(bytes=digest[:16], version=5))
    return bom


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    out = root / "artifacts" / "sbom.cdx.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(build(root), indent=2, sort_keys=True) + "\n")
    print(f"wrote {out.relative_to(root)}")


if __name__ == "__main__":
    main()
