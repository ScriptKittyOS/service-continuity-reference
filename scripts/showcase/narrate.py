# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Write narration.json from the measured numbers.

  python3 scripts/showcase/narrate.py --summary artifacts/showcase/summary.json \
      --metrics artifacts/showcase/metrics.json --out scripts/showcase/narration.json

Each scene has:
  key      name; the voice clip is <key>.wav and the card (if any) is <key>.png
  phase    the scenario phase whose footage the scene starts at (or null for a card)
  layout   stage (full screen telemetry), split (real app 40% / telemetry 60%) or card
  pre_s    start this many seconds before the phase begins (default 0)
  offset_s start this many seconds after the phase begins (default 0)
  text     what is shown as subtitles (digits)
  speech   what the voice reads (numbers spelled out)

Every number is filled in from the measured values; change the template, not the
numbers. Run it again after each real run so the text matches that run.
"""
import argparse
import json
from pathlib import Path

import facts as F

HERE = Path(__file__).resolve().parent


def cap_sentences(t):
    out, up = [], True
    for ch in t:
        out.append(ch.upper() if up and ch.isalpha() else ch)
        if ch.isalpha():
            up = False
        elif ch in ".?!":
            up = True
    return "".join(out)


def build(f):
    """Return the scene list. `d` holds digit forms and `w` word forms of the same values."""
    d = {
        "sessions": F.thousands(f["sessions"]), "windows": str(f["windows"]),
        "attempted": F.thousands(f["attempted"]), "created": F.thousands(f["created"]),
        "taken": F.thousands(f["taken"]), "db_refused": F.thousands(f["db_refused"]),
        "peak_procs": F.thousands(f["peak_procs"]), "double": str(f["double"]), "bad_events": str(f["bad_events"]),
        "made_while_down": str(f["made_while_down"]), "outage_s": str(f["outage_s"]), "total_s": str(f["total_s"]),
        "others": F.thousands(f["others"]), "recover": F.show_seconds(f["recover_ms"]),
        "helper": F.show_seconds(f["helper_ms"]), "cap": F.show_seconds(f["cap_ms"]), "clerk": F.show_seconds(f["clerk_ms"]),
        "sup_restarts": str(f["sup_restarts_outage"]),
    }
    w = {
        "sessions": F.say_int(f["sessions"]), "windows": F.say_int(f["windows"]),
        "attempted": F.say_int(f["attempted"]), "created": F.say_int(f["created"]),
        "taken": F.say_int(f["taken"]), "db_refused": F.say_int(f["db_refused"]),
        "peak_procs": F.say_int(f["peak_procs"]), "double": F.say_int(f["double"]), "bad_events": F.say_int(f["bad_events"]),
        "made_while_down": F.say_int(f["made_while_down"]), "outage_s": F.say_int(f["outage_s"]), "total_s": F.say_int(f["total_s"]),
        "others": F.say_int(f["others"]), "recover": F.say_seconds(f["recover_ms"]),
        "helper": F.say_seconds(f["helper_ms"]), "cap": F.say_seconds(f["cap_ms"]), "clerk": F.say_seconds(f["clerk_ms"]),
        "sup_restarts": F.say_int(f["sup_restarts_outage"]),
    }
    if "kb_each" in f:
        d["kb"] = "%.1f" % f["kb_each"]
        w["kb"] = F.say_dec(f["kb_each"])
        d["mb"] = "%.1f" % f["mb_total"]
        w["mb"] = F.say_dec(f["mb_total"])
        mem = " Each one averages {kb} kilobytes."
    else:
        mem = ""

    S = lambda key, phase, layout, text, **kw: dict(key=key, phase=phase, layout=layout, text=text, **kw)
    scenes = [
        S("hook", "race", "stage", "What happens to a booking system when {sessions} clients fight over {windows} windows, and parts of it start to die? This is a real run, with real measurements.", offset_s=4),
        S("title", None, "card", "This is a booking service built with Elixir and Phoenix, running on the BEAM. We will break it on purpose, and watch what it does.", card="title"),
        S("sessions", "warmup", "stage", "{sessions} simulated clients arrive, each its own lightweight BEAM process, running the same booking code as the page." + mem, pre_s=3),
        S("race", "race", "split", "Now they race for the same {windows} windows. The database allows one winner per window. {created} bookings were made, and {taken} attempts were refused because the window was taken."),
        S("helper", "crash_helper", "stage", "We kill the Rust helper with a hard kill. It is back in {helper}, most of that a retry delay we chose. Then we kill the process that owns it, and a supervisor restarts that in {cap}. Bookings never stop."),
        S("one", "crash_one", "stage", "Now we kill one client. Its supervisor replaces it in {clerk}. The other {others} carry on untouched."),
        S("outage", "db_outage", "split", "Now we switch the database off for {outage_s} seconds. The app does not pretend. It refuses what it cannot keep, {db_refused} attempts in all, and makes {made_while_down} bookings while the database is down. The page says the desk is unavailable, instead of guessing. No supervisor had to restart anything.", offset_s=5),
        S("recovery", "db_outage", "stage", "We switch it back on. The first booking goes through {recover} later. Then the load stops, confirmations drain, and the database is checked row by row.", offset_s=13),
        S("why_process", None, "card", "Why the BEAM, first. Processes are tiny. Here a client process averaged {kb} kilobytes, so every client can have its own, and a failure stays inside it." if mem else "Why the BEAM, first. Processes are tiny, so every client can have its own, and a failure stays inside it.", card="why_process"),
        S("why_supervisor", None, "card", "Second, supervisors. With the one-for-one strategy, a crashed part is restarted alone. Nothing else is touched.", card="why_supervisor"),
        S("why_database", None, "card", "Third, the database decides. A constraint allows one booking per window, and the outbox records every event. That gives {double} double bookings, and {bad_events} lost events.", card="why_database"),
        S("why_refusal", None, "card", "Last, honesty under failure. When the database is down, the service says so, and writes nothing wrong.", card="why_refusal"),
        S("closing", None, "card", "In {total_s} seconds, {attempted} booking attempts. {double} double bookings. {bad_events} lost events. {made_while_down} bookings made while the database was down. Simulated clients, real database, real kills.", card="closing"),
    ]
    out = []
    for sc in scenes:
        sc = dict(sc)
        text = sc.pop("text")
        sc["text"] = text.format(**d)
        sc["speech"] = cap_sentences(text.format(**w))
        out.append(sc)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--summary", required=True)
    ap.add_argument("--metrics")
    ap.add_argument("--out", default=str(HERE / "narration.json"))
    a = ap.parse_args()
    f = F.load(a.summary, a.metrics)
    scenes = build(f)
    Path(a.out).write_text(json.dumps({"SPDX-FileCopyrightText": "2026 Sudo Apt Holdings LLC", "SPDX-License-Identifier": "Apache-2.0", "version": 1, "scenes": scenes}, indent=2, ensure_ascii=False) + "\n")
    words = sum(len(s["speech"].split()) for s in scenes)
    print("narrate: %d scenes, %d words, about %.0f s of speech" % (len(scenes), words, words / 2.6))


if __name__ == "__main__":
    main()
