# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Record the showcase run as two 1920x1080 videos at the same time.

  stage.webm  the telemetry page (SHOWCASE_HTTP_PORT, default 8099)
  app.webm    the real app page (https://localhost:SC_PORT+1)

and write timeline.json: when each phase began, in seconds from the start of each
video. It stops 3 s after the phase becomes "done".

Start this BEFORE the scenario finishes its countdown. It waits for a live
metrics.json (a leftover one from an earlier run, already "done", is ignored),
then opens both pages. Run the scenario with SHOWCASE_COUNTDOWN_S=12 or more so
that both videos are rolling before the first phase.

The lab certificate is trusted exactly as scripts/browser_smoke.py does it: one
public-key pin (--ignore-certificate-errors-spki-list). Certificate checking is
never switched off.

Usage (from the repository root):
  python3 scripts/showcase/record.py --out artifacts/showcase/rec
Playwright and a Chromium are needed (CHROMIUM=/path/to/chrome).
"""
import argparse
import base64
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

REPO = Path(__file__).resolve().parent.parent.parent
SIZE = {"width": 1920, "height": 1080}


def page_key_hash(lab):
    """Hash of the page certificate's public key, in the form Chromium wants."""
    pem = (lab / "page.crt").read_bytes()
    pub = subprocess.run(["openssl", "x509", "-noout", "-pubkey"], input=pem, capture_output=True, check=True).stdout
    der = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "der"], input=pub, capture_output=True, check=True).stdout
    return base64.b64encode(hashlib.sha256(der).digest()).decode()


def read_metrics(src):
    """Latest snapshot, or None if it is missing or half written."""
    try:
        if src.startswith("http"):
            with urllib.request.urlopen(src, timeout=2) as r:
                return json.loads(r.read())
        return json.loads(Path(src).read_text())
    except (OSError, ValueError):
        return None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(REPO / "artifacts/showcase/rec"))
    ap.add_argument("--metrics", default=str(REPO / "artifacts/showcase/metrics.json"), help="path or http URL")
    ap.add_argument("--stage-url", default="http://127.0.0.1:%s/" % os.getenv("SHOWCASE_HTTP_PORT", "8099"))
    ap.add_argument("--app-url", default="https://localhost:%d/" % (int(os.getenv("SC_PORT", "4010")) + 1))
    ap.add_argument("--lab", default=os.getenv("SC_LAB_DIR") or str(REPO / ".lab"))
    ap.add_argument("--wait-s", type=float, default=600, help="how long to wait for a live scenario")
    ap.add_argument("--max-s", type=float, default=400, help="stop recording after this long even if not done")
    ap.add_argument("--tail-s", type=float, default=3.0, help="keep recording this long after done")
    args = ap.parse_args()

    out = Path(args.out)
    shutil.rmtree(out, ignore_errors=True)
    (out / "tmp_stage").mkdir(parents=True)
    (out / "tmp_app").mkdir(parents=True)

    # 1. wait for a live run.
    print("record: waiting for a live scenario at %s" % args.metrics, flush=True)
    deadline = time.monotonic() + args.wait_s
    first = None
    while time.monotonic() < deadline:
        m = read_metrics(args.metrics)
        if m and m.get("phase") not in (None, "done"):
            first = m
            break
        time.sleep(0.2)
    if not first:
        sys.exit("record: no live scenario seen")
    if first["phase"] != "standby":
        print("record: WARNING first phase seen is %r, not standby. Use SHOWCASE_COUNTDOWN_S=12 so recording starts first." % first["phase"], flush=True)

    launch_args = []
    if args.app_url.startswith("https://"):
        lab = Path(args.lab)
        if not (lab / "page.crt").exists():
            sys.exit("record: %s/page.crt not found (set --lab or SC_LAB_DIR)" % lab)
        launch_args.append("--ignore-certificate-errors-spki-list=" + page_key_hash(lab))

    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM") or None, args=launch_args)
        ctx = {}
        page = {}
        t0 = {}
        for name, url in (("stage", args.stage_url), ("app", args.app_url)):
            ctx[name] = browser.new_context(
                viewport=SIZE, screen=SIZE, device_scale_factor=1,
                record_video_dir=str(out / ("tmp_" + name)), record_video_size=SIZE,
            )
            before = time.monotonic()
            page[name] = ctx[name].new_page()
            after = time.monotonic()
            t0[name] = (before + after) / 2  # recording begins somewhere inside new_page()
            page[name].goto(url, wait_until="domcontentloaded")
        # The app page is a LiveView: wait until it is connected.
        try:
            page["app"].wait_for_selector(".phx-connected", timeout=20000)
        except Exception as e:  # keep recording; the timeline still works
            print("record: WARNING app page not confirmed connected: %s" % e, flush=True)
        print("record: both videos rolling", flush=True)

        # 2. follow the phases.
        phases = []
        seen = None
        done_at = None
        started = time.monotonic()
        last = first
        while True:
            now = time.monotonic()
            m = read_metrics(args.metrics)
            if m and m.get("phase"):
                last = m
                if m["phase"] != seen:
                    seen = m["phase"]
                    # The snapshot says how long the phase has run. Snapshots are written
                    # every 250 ms, so the true start is a little earlier than that.
                    start = now - float(m.get("phase_elapsed_s") or 0) - 0.125
                    phases.append({
                        "phase": seen,
                        "stage_s": round(start - t0["stage"], 3),
                        "app_s": round(start - t0["app"], 3),
                        "run_t": m.get("t"),
                    })
                    print("record: phase %-13s at stage %.2f s" % (seen, start - t0["stage"]), flush=True)
                if seen == "done" and done_at is None:
                    done_at = now
            if done_at is not None and now - done_at >= args.tail_s:
                break
            if now - started > args.max_s:
                print("record: WARNING --max-s reached before done", flush=True)
                break
            time.sleep(0.1)
        end = time.monotonic()

        files = {}
        for name in ("stage", "app"):
            ctx[name].close()
            files[name] = Path(page[name].video.path())
        browser.close()

    final = {}
    for name in ("stage", "app"):
        dest = out / (name + ".webm")
        shutil.move(str(files[name]), str(dest))
        shutil.rmtree(out / ("tmp_" + name), ignore_errors=True)
        final[name] = {"file": dest.name, "duration_hint_s": round(end - t0[name], 3)}
    timeline = {
        "version": 1,
        "note": "times are seconds from the start of each video; phase starts are accurate to about 0.3 s",
        "videos": final,
        "phases": phases,
        "end": {"stage_s": round(end - t0["stage"], 3), "app_s": round(end - t0["app"], 3)},
        "complete": phases[-1]["phase"] == "done" if phases else False,
    }
    (out / "timeline.json").write_text(json.dumps(timeline, indent=2) + "\n")
    if last.get("summary"):
        (out / "summary.json").write_text(json.dumps(last["summary"], indent=2) + "\n")
    print("record: wrote %s" % (out / "timeline.json"), flush=True)


if __name__ == "__main__":
    main()
