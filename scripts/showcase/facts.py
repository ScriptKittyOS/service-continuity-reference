# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""The measured numbers used by the narration and the cards.

Everything comes from summary.json (written by showcase.exs) and, for the memory
figures, from the last snapshot in metrics.json. Nothing is typed in by hand.
"""
import json
from pathlib import Path

ONES = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
TENS = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]


def say_int(n):
    """An integer as English words, for the voice."""
    n = int(n)
    if n < 0:
        return "minus " + say_int(-n)
    if n < 20:
        return ONES[n]
    if n < 100:
        return TENS[n // 10] + ("-" + ONES[n % 10] if n % 10 else "")
    if n < 1000:
        return ONES[n // 100] + " hundred" + (" and " + say_int(n % 100) if n % 100 else "")
    if n < 1000000:
        return say_int(n // 1000) + " thousand" + ((" and " if n % 1000 < 100 else " ") + say_int(n % 1000) if n % 1000 else "")
    return say_int(n // 1000000) + " million" + (" " + say_int(n % 1000000) if n % 1000000 else "")


def say_dec(x, places=1):
    """A decimal as words: 77.4 is seventy-seven point four."""
    s = ("%." + str(places) + "f") % x
    whole, frac = s.split(".")
    if set(frac) == {"0"}:
        return say_int(whole)
    return say_int(whole) + " point " + " ".join(ONES[int(c)] for c in frac)


def say_seconds(ms):
    """Milliseconds as a spoken duration."""
    if ms >= 1000:
        return say_dec(ms / 1000, 1 if ms >= 10000 else 2) + " seconds"
    return say_int(round(ms)) + " milliseconds"


def show_seconds(ms):
    return ("%.2f s" % (ms / 1000)) if ms >= 1000 else ("%d ms" % round(ms))


def thousands(n):
    return "{:,}".format(int(n))


def load(summary_path, metrics_path=None):
    summ = json.loads(Path(summary_path).read_text())
    last = {}
    if metrics_path and Path(metrics_path).exists():
        last = json.loads(Path(metrics_path).read_text())
    b, inc, cfg = summ["bookings"], summ["incidents"], summ["config"]
    f = {
        "sessions": cfg["sessions"],
        "windows": cfg["windows"],
        "total_s": round(summ["total_seconds"]),
        "attempted": b["attempted"],
        "created": b["created"],
        "taken": b["refused_taken"],
        "repeats": b["repeats_recognized"],
        "db_refused": b["refused_db_unavailable"],
        "peak_procs": summ["peak_beam_processes"],
        "double": summ["must_be_zero"]["double_bookings_final"],
        "double_max": summ["must_be_zero"]["double_bookings_max_seen_during_run"],
        "bad_events": summ["must_be_zero"]["bookings_without_exactly_one_event_final"],
        "inbox_lag": summ["must_be_zero"]["inbox_lag_after_settle"],
        "made_while_down": inc["db"]["bookings_created_while_down"],
        "outage_s": inc["db"]["outage_seconds_with_database_down"],
        "recover_ms": inc["db"]["time_to_recover_ms"],
        "sup_restarts_outage": inc["db"]["supervisor_restarts_during_outage"],
        "helper_ms": inc["helper"]["restart_ms"],
        "cap_ms": inc["capacity_process"]["restart_ms"],
        "clerk_ms": inc["clerk"]["replaced_in_ms"],
        "others": inc["clerk"]["other_sessions_count"],
        "ok": summ["ok"],
    }
    # Memory figures live in the last metrics snapshot, not in summary.json.
    if last:
        s, bm = last["sessions"], last["beam"]
        f["kb_each"] = s["avg_memory_bytes"] / 1024
        f["mb_total"] = s["total_memory_bytes"] / 1048576
        f["procs_before"] = bm["process_count_at_start"]
        f["procs_now"] = bm["process_count"]
    return f
