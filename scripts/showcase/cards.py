# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Render the title, "Why the BEAM" and closing cards to 1920x1080 PNG.

  python3 scripts/showcase/cards.py --summary artifacts/showcase/summary.json \
      --metrics artifacts/showcase/metrics.json --out artifacts/showcase/cards

Every number comes from summary.json (and the last metrics.json snapshot for the
memory figures) through facts.py. The lowest 156 px are left empty: compose.py
burns the subtitles there. Needs Playwright and CHROMIUM=/path/to/chrome.
"""
import argparse
import html
import os
from pathlib import Path

from playwright.sync_api import sync_playwright

import facts as F

CSS = """
:root { --bg:#0b1118; --panel:#121b25; --edge:#2a3947; --text:#e9f0f6; --dim:#8fa2b3;
  --green:#2fd27a; --red:#ff4d4d; --amber:#ffb02e; --cyan:#4cc9f0;
  --sans: system-ui,-apple-system,"Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;
  --mono: ui-monospace,"SF Mono",Menlo,Consolas,"Liberation Mono",monospace; }
* { box-sizing:border-box; margin:0; padding:0; }
html,body { width:1920px; height:1080px; background:var(--bg); color:var(--text); font-family:var(--sans); overflow:hidden; }
.wrap { position:absolute; left:0; top:0; width:1920px; height:924px; padding:72px 96px 0; display:flex; flex-direction:column; }
.kicker { font-size:30px; letter-spacing:4px; text-transform:uppercase; color:var(--cyan); font-weight:700; }
h1 { font-size:116px; line-height:1.04; font-weight:800; margin-top:22px; letter-spacing:-1px; }
h2 { font-size:84px; line-height:1.08; font-weight:800; margin-top:18px; }
.lede { font-size:38px; line-height:1.35; color:var(--dim); margin-top:30px; max-width:1500px; }
.stats { display:grid; grid-template-columns:repeat(var(--n),1fr); gap:24px; margin-top:auto; margin-bottom:40px; }
.stat { background:var(--panel); border:2px solid var(--edge); border-radius:18px; padding:26px 28px; display:flex; flex-direction:column; justify-content:space-between; min-height:250px; }
.stat .v { font-family:var(--mono); font-size:92px; font-weight:800; line-height:1; white-space:nowrap; }
.stat .l { font-size:27px; line-height:1.25; color:var(--dim); margin-top:18px; }
.stat.good { border-color:var(--green); } .stat.good .v { color:var(--green); }
.stat.amber .v { color:var(--amber); } .stat.cyan .v { color:var(--cyan); }
.rule { height:6px; width:180px; background:var(--cyan); border-radius:3px; margin-top:34px; }
.foot { font-size:25px; color:var(--dim); margin-bottom:26px; line-height:1.4; }
.big { display:grid; grid-template-columns:repeat(4,1fr); gap:24px; margin-top:34px; }
.big .stat { min-height:222px; } .big .v { font-size:80px; }
.num { font-family:var(--mono); font-size:30px; color:var(--cyan); font-weight:800; }
"""


def esc(x):
    return html.escape(str(x))


def stat(value, label, cls=""):
    return '<div class="stat %s"><div class="v">%s</div><div class="l">%s</div></div>' % (cls, esc(value), esc(label))


def page(body):
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><style>%s</style></head><body>%s</body></html>' % (CSS, body)


def build(f):
    n = F.thousands
    cards = {}
    cards["title"] = page(
        '<div class="wrap" style="justify-content:center; padding-bottom:60px"><div class="kicker">Elixir &middot; Phoenix &middot; the BEAM</div>'
        '<h1>What the BEAM gives you,<br>measured</h1><div class="rule"></div>'
        '<div class="lede">%s simulated clients fight over %s booking windows while we break the service on purpose. '
        'The database and the Rust helper are real. Every number in this video was measured by the run itself.</div></div>'
        % (esc(n(f["sessions"])), esc(f["windows"])))

    mem = ""
    if "kb_each" in f:
        mem = stat("%.1f KB" % f["kb_each"], "average memory of one client process", "cyan")
    cards["why_process"] = page(
        '<div class="wrap"><div class="kicker">Why the BEAM &middot; 1 of 4</div><h2>Processes are tiny</h2>'
        '<div class="lede">Each client is its own lightweight process, with its own memory and its own failure. '
        'Hundreds of them cost little, so every client can have one.</div>'
        '<div class="stats" style="--n:%d">%s%s%s</div></div>' % (
            3 if mem else 2, mem, stat(n(f["sessions"]), "simulated clients, one process each"),
            stat(n(f["peak_procs"]), "BEAM processes in the node at peak")))

    cards["why_supervisor"] = page(
        '<div class="wrap"><div class="kicker">Why the BEAM &middot; 2 of 4</div><h2>A supervisor restarts one part, alone</h2>'
        '<div class="lede">Strategy <span class="num">one_for_one</span>: when a child crashes, only that child is restarted. '
        'Nothing else is touched.</div>'
        '<div class="stats" style="--n:4">%s%s%s%s</div></div>' % (
            stat(F.show_seconds(f["clerk_ms"]), "one killed client replaced", "good"),
            stat(n(f["others"]), "other clients untouched", "good"),
            stat(F.show_seconds(f["cap_ms"]), "killed helper owner restarted by its supervisor", "good"),
            stat(F.show_seconds(f["helper_ms"]), "Rust helper back, including a 1.5 s retry delay we set", "amber")))

    cards["why_database"] = page(
        '<div class="wrap"><div class="kicker">Why the BEAM &middot; 3 of 4</div><h2>The database decides</h2>'
        '<div class="lede">A database constraint allows one booking per window, and the outbox records each event with its booking. '
        'Many fast clients cannot talk their way around either.</div>'
        '<div class="stats" style="--n:4">%s%s%s%s</div></div>' % (
            stat(f["double"], "double bookings, checked in SQL", "good"),
            stat(f["bad_events"], "bookings missing their event", "good"),
            stat(n(f["created"]), "bookings made"),
            stat(n(f["taken"]), "attempts refused, window taken")))

    cards["why_refusal"] = page(
        '<div class="wrap"><div class="kicker">Why the BEAM &middot; 4 of 4</div><h2>Honest when it breaks</h2>'
        '<div class="lede">With the database off, the service says so and writes nothing wrong. '
        'No supervisor had to restart anything, and recovery needed no human.</div>'
        '<div class="stats" style="--n:4">%s%s%s%s</div></div>' % (
            stat("%d s" % f["outage_s"], "database switched off"),
            stat(n(f["db_refused"]), "attempts refused safely", "amber"),
            stat(f["made_while_down"], "bookings made while it was down", "good"),
            stat(F.show_seconds(f["recover_ms"]), "to the first booking after it came back", "cyan")))

    tiles = [
        stat(n(f["sessions"]), "simulated clients"),
        stat(n(f["attempted"]), "booking attempts in %d s" % f["total_s"]),
        stat(n(f["created"]), "bookings made"),
        stat(n(f["taken"]), "refused, window taken"),
        stat(f["double"], "double bookings", "good"),
        stat(f["bad_events"], "events missing", "good"),
        stat(f["made_while_down"], "booked while the database was down", "good"),
        stat(n(f["db_refused"]), "refused safely during the outage", "amber"),
    ]
    cards["closing"] = page(
        '<div class="wrap"><div class="kicker">One real run</div><h2>The run, in numbers</h2>'
        '<div class="big">%s</div>'
        '<div class="foot" style="margin-top:auto">Clients are simulated: plain BEAM processes calling the same booking code as the page. '
        'The database, the Rust helper, the supervisors and the kills are real.</div></div>' % "".join(tiles))
    return cards


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--summary", required=True)
    ap.add_argument("--metrics")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    f = F.load(a.summary, a.metrics)
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    cards = build(f)
    with sync_playwright() as pw:
        b = pw.chromium.launch(executable_path=os.getenv("CHROMIUM") or None)
        pg = b.new_page(viewport={"width": 1920, "height": 1080}, device_scale_factor=1)
        for name, doc in cards.items():
            (out / (name + ".html")).write_text("<!-- SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC -->\n<!-- SPDX-License-Identifier: Apache-2.0 -->\n" + doc)
            pg.set_content(doc)
            pg.screenshot(path=str(out / (name + ".png")))
            print("cards: wrote %s.png" % name)
        b.close()


if __name__ == "__main__":
    main()
