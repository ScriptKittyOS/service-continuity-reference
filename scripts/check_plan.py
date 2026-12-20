# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Fail closed on out-of-order, blocked, or undocumented delivery claims."""
from pathlib import Path
import re
from graphlib import TopologicalSorter

root = Path(__file__).resolve().parents[1]
register = (root / "docs/SLICES.md").read_text()
rows = re.findall(r"^\| (\d\d) \| (\w+) \| ([\d, -]+) \| \[([^\]]+)\]\(([^)]+)\) \| ([^|]+) \|$", register, re.M)

def require(ok, why):
    if not ok:
        raise SystemExit(why)

require([r[0] for r in rows] == [f"{i:02}" for i in range(18)], "Need one ordered row for every slice 00–17")
state = {r[0]:r[1] for r in rows}
graph = {}
for num, status, deps, title, path, proof in rows:
    require(status in {"verified", "ready", "blocked", "active", "review"}, f"{num}: unknown status")
    need = [] if deps == "-" else [x.strip() for x in deps.split(",")]
    require(all(x in state and x < num for x in need), f"{num}: dependencies must exist earlier")
    graph[num] = need
    if status != "blocked":
        require(all(state[x] == "verified" for x in need), f"{num}: prerequisite missing")
    require(path.startswith(f"slices/{num}-"), f"{num}: unexpected path")
    card = (root / "docs" / path).read_text()
    require(card.startswith(f"# {num} · {title}\n"), f"{num}: heading mismatch")
    for part in ("Objective","Implementation","Acceptance","Stop","Evidence"):
        require(re.search(rf"^## {part}\n\n\S",card,re.M), f"{num}: incomplete {part}")
    if status == "verified":
        require(proof != "-" and (root / proof).is_file(), f"{num}: evidence file missing")
        require(f"## {num} " in (root / proof).read_text(), f"{num}: missing evidence section")
require(sum(s=="active" for s in state.values())<=1,"Only one active slice per branch")
list(TopologicalSorter(graph).static_order())
print("Plan structure OK.",sum(s=="verified" for s in state.values()),"verified. Ready:",[n for n,s in state.items() if s=="ready"])
