#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
"""Ask the OSV database about every Hex package pinned in mix.lock.

usage: advisories.py <mix.lock>

Only the package name and version leave this machine. Exit 1 lists each
package, version and advisory id. It also exits 1 when it cannot answer
(network error, unreadable lock, no packages): no answer is never a pass.
Set OSV_URL to point the check at a local stub in tests.
"""
import json
import os
import re
import sys
import urllib.request

OSV_URL = os.environ.get("OSV_URL", "https://api.osv.dev/v1/querybatch")
BATCH = 500
# One lock entry looks like:  "plug": {:hex, :plug, "1.16.1", "checksum", ...
ENTRY = re.compile(r'^\s*"[^"]+":\s*\{:(\w+),\s*:([\w]+),\s*"([^"]+)"')


def post_json(url, body):
    """The only network call in this file."""
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def read_lock(path):
    packages, other = [], []
    with open(path, encoding="utf-8") as f:
        for line in f:
            if not line.strip() or line.strip() in ("%{", "}"):
                continue
            m = ENTRY.match(line)
            if not m:
                other.append(line.strip())
            elif m.group(1) == "hex":
                packages.append((m.group(2), m.group(3)))
            else:
                other.append(line.strip())
    return packages, other


def query(url, packages):
    """Return {(name, version): [ids]}, following next_page_token for each package."""
    found = {}
    for start in range(0, len(packages), BATCH):
        chunk = packages[start:start + BATCH]
        pending = [
            (pkg, {"package": {"name": pkg[0], "ecosystem": "Hex"}, "version": pkg[1]})
            for pkg in chunk
        ]
        while pending:
            reply = post_json(url, {"queries": [q for _, q in pending]})
            results = reply.get("results")
            if not isinstance(results, list) or len(results) != len(pending):
                raise ValueError("answer does not match the question")
            again = []
            for (pkg, q), res in zip(pending, results):
                ids = [v["id"] for v in res.get("vulns", [])]
                found.setdefault(pkg, []).extend(ids)
                if res.get("next_page_token"):
                    again.append((pkg, dict(q, page_token=res["next_page_token"])))
            pending = again
    return found


def main():
    if len(sys.argv) != 2:
        print("usage: advisories.py <mix.lock>")
        return 2
    try:
        packages, other = read_lock(sys.argv[1])
    except (OSError, UnicodeDecodeError) as e:
        print(f"advisories: cannot read lock: {e}")
        return 1
    if other:
        print(f"advisories: {len(other)} lock line(s) not understood, first: {other[0]}")
        return 1
    if not packages:
        print("advisories: lock holds zero Hex packages, refusing to pass")
        return 1
    try:
        found = query(OSV_URL, packages)
    except Exception as e:  # any failure to get an answer fails the check
        print(f"advisories: no answer from {OSV_URL}: {type(e).__name__}: {e}")
        return 1
    hits = [(n, v, i) for (n, v), ids in sorted(found.items()) for i in sorted(set(ids))]
    for name, version, ident in hits:
        print(f"{name} {version} {ident}")
    if hits:
        return 1
    print(f"advisories: {len(packages)} packages, no known advisories")
    return 0


if __name__ == "__main__":
    sys.exit(main())
