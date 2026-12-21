# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Optional local demonstration video. Walks the story in docs/DEMO.md in one browser window.

Same environment as browser_smoke.py (CHROMIUM, SC_PORT, SC_LAB_DIR) plus VIDEO_DIR, the
folder that receives demo.webm and timeline.json. Every step asserts what it shows, so a wrong video fails.

Subtitles: each step puts a fixed-position div at the bottom of the page with page.evaluate and
plain textContent. The page policy is script-src 'self', which blocks inline scripts and
eval from the page itself. Playwright's evaluate and add_init_script run through the
DevTools protocol, not as inline scripts in the page, so the policy does not stop them.

Narration: NARRATION lists (key, subtitle, spoken text). scripts/narrate_video.py makes one
voice clip per key. With NARRATION_DIR set (a folder holding durations.json), each subtitle
stays up at least as long as its clip plus a short gap. timeline.json records when each
subtitle appeared, so the clips can be laid onto the video afterwards.
"""
import base64
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path


NARRATION = [
    ("intro", "This is a local lab with made-up data. One desk books thirty-minute windows for three services.",
     "This is a local lab with made-up data. One desk books thirty-minute windows for three services."),
    ("book", "We book the first open window. The database gives it a ticket.",
     "We book the first open window. The database gives it a ticket."),
    ("deliver", "The confirmation goes through the outbox, and is delivered.",
     "The confirmation goes through the outbox, and is delivered."),
    ("refuse", "Another tab books the next window first. A late click from this page, for that same window, is refused. There is one winner per window.",
     "Another tab books the next window first. A late click from this page, for that same window, is refused. There is one winner per window."),
    ("repeat", "Sending the same request again is recognized. It makes no second booking, and no second event.",
     "Sending the same request again is recognized. It makes no second booking, and no second event."),
    ("dbdown", "Now we stop the database.", "Now we stop the database."),
    ("dbdown_seen", "The page says the desk is unavailable, and disables every button, instead of guessing.",
     "The page says the desk is unavailable, and disables every button, instead of guessing."),
    ("dbup", "Now the database comes back.", "Now the database comes back."),
    ("dbup_seen", "The page reconnects by itself, and nothing is lost.",
     "The page reconnects by itself, and nothing is lost."),
    ("reload", "After a reload, both bookings are still there, because they live in the database.",
     "After a reload, both bookings are still there, because they live in the database."),
    ("cancel", "Cancelling opens the window again, and the cancellation is delivered too.",
     "Cancelling opens the window again, and the cancellation is delivered too."),
    ("end", "One winner per window. Repeats are safe. And the state survives a database outage.",
     "One winner per window. Repeats are safe. And the state survives a database outage."),
]
PAUSE = 2500  # milliseconds a viewer needs to read a subtitle and see the result (no narration)
LIMIT = 180  # seconds, whole run, the database restart included
GAP = 0.6  # seconds of quiet after each spoken clip
SUBTITLE = dict((key, sub) for key, sub, _ in NARRATION)


def page_key_hash(lab):
    """Hash of the page certificate's public key, in the form Chromium wants.

    The browser then trusts exactly this one key and nothing else. We do not
    switch certificate checking off.
    """
    pem = (lab / "page.crt").read_bytes()
    pub = subprocess.run(["openssl", "x509", "-noout", "-pubkey"], input=pem, capture_output=True, check=True).stdout
    der = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "der"], input=pub, capture_output=True, check=True).stdout
    return base64.b64encode(hashlib.sha256(der).digest()).decode()


def draw(page, text):
    """Fixed-position subtitle at the bottom of the page. Plain textContent, never innerHTML."""
    page.evaluate(
        """(text) => {
            let box = document.getElementById("demo-subtitle");
            if (!box) {
                box = document.createElement("div");
                box.id = "demo-subtitle";
                box.style.cssText = "position:fixed;bottom:28px;left:50%;transform:translateX(-50%);" +
                    "z-index:2147483647;max-width:90%;box-sizing:border-box;padding:12px 22px;" +
                    "background:rgba(0,0,0,0.78);color:#fff;font:600 26px/1.35 sans-serif;" +
                    "text-align:center;border-radius:10px";
                document.body.appendChild(box);
            }
            box.textContent = text;
        }""",
        text,
    )


class Subtitles:
    """Shows each step's subtitle, keeps it up long enough, and records when it appeared."""

    def __init__(self, page, created, durations):
        self.page = page
        self.created = created  # time.monotonic() right after the recorded page was created
        self.durations = durations  # {key: seconds} or None
        self.timeline = []
        self.due = None  # monotonic time before which the next subtitle must not appear

    def hold(self):
        """Wait out the rest of the current subtitle's minimum time."""
        if self.due is not None:
            remaining = self.due - time.monotonic()
            if remaining > 0:
                self.page.wait_for_timeout(int(remaining * 1000))
            self.due = None

    def show(self, key):
        self.hold()
        draw(self.page, SUBTITLE[key])
        now = time.monotonic()
        self.timeline.append({"key": key, "t": round(now - self.created, 3)})
        if self.durations is None:
            self.page.wait_for_timeout(PAUSE)
        else:
            self.due = now + self.durations[key] + GAP

    def redraw(self, key):
        """Draw the same subtitle again, for example after a reload cleared the page."""
        draw(self.page, SUBTITLE[key])

    def pause(self):
        """The old fixed pause. With narration, the subtitle timing replaces it."""
        if self.durations is None:
            self.page.wait_for_timeout(PAUSE)


def connect(page, url):
    page.goto(url, wait_until="domcontentloaded")
    expect(page.locator(".phx-connected")).to_be_visible()


def main():
    global expect
    from playwright.sync_api import sync_playwright, expect

    url = "https://localhost:" + os.getenv("SC_PORT", "4010")
    lab = Path(os.getenv("SC_LAB_DIR") or Path(__file__).resolve().parent.parent / ".lab")
    video_dir = os.getenv("VIDEO_DIR")
    if not video_dir:
        sys.exit("VIDEO_DIR is not set. Give a folder for the video, for example: VIDEO_DIR=artifacts/video make video")
    video_dir = Path(video_dir)
    video_dir.mkdir(parents=True, exist_ok=True)
    durations = None
    if os.getenv("NARRATION_DIR"):
        file = Path(os.environ["NARRATION_DIR"]) / "durations.json"
        if not file.is_file():
            sys.exit(f"{file} is missing. Run: python3 scripts/narrate_video.py voices <folder>")
        durations = json.loads(file.read_text())
        missing = [key for key, _, _ in NARRATION if key not in durations]
        if missing:
            sys.exit(f"{file} has no duration for: {', '.join(missing)}")

    started = time.monotonic()
    with sync_playwright() as runner:
        browser = runner.chromium.launch(
            executable_path=os.getenv("CHROMIUM"),
            args=["--ignore-certificate-errors-spki-list=" + page_key_hash(lab)],
        )
        size = {"width": 1280, "height": 800}
        context = browser.new_context(viewport=size, record_video_dir=str(video_dir), record_video_size=size)
        errors = []
        page = context.new_page()
        created = time.monotonic()
        subs = Subtitles(page, created, durations)
        # A second tab plays "someone else". It is a helper and is not the story.
        other = context.new_page()
        for tab in (page, other):
            tab.on("pageerror", lambda err: errors.append(str(err)))
            tab.on("console", lambda msg: errors.append(msg.text) if msg.type == "error" else None)
        connect(other, url)
        connect(page, url)
        # Start from the page and its own first available window (same lookup as browser_smoke.py).
        available = page.locator('[id^="reserve-"]')
        expect(available.first).to_be_enabled()
        ids = [available.nth(i).get_attribute("id").split("-")[-1] for i in range(2)]
        slot, rival = ids[0], ids[1]

        subs.show("intro")
        expect(page.locator("#service-documents")).to_have_attribute("aria-pressed", "true")
        expect(page.locator("#counts")).to_be_visible()

        subs.show("book")
        page.locator("#reserve-" + slot).click()
        expect(page.locator("#cancel-" + slot)).to_be_visible()
        expect(page.locator("#feedback")).to_contain_text("Reserved")
        subs.show("deliver")
        expect(page.locator("#timeline li").first).to_contain_text("Delivered")

        subs.show("refuse")
        # Keep a copy of this page's own valid Reserve button, as a tab that has not caught up would have.
        page.evaluate(
            "(id) => { window.__stale = document.getElementById(id).cloneNode(true); }",
            "reserve-" + rival,
        )
        other.locator("#reserve-" + rival).click()
        expect(page.locator("#cancel-" + rival)).to_be_visible()
        subs.pause()
        page.evaluate("() => document.getElementById('console').appendChild(window.__stale)")
        page.locator("#reserve-" + rival).click()
        expect(page.locator("#feedback")).to_contain_text("Someone else just reserved this window")
        expect(page.locator("#cancel-" + rival)).to_be_visible()
        subs.pause()

        subs.show("repeat")
        page.locator("#repeat").click()
        expect(page.locator("#feedback")).to_contain_text("Repeat recognized")
        subs.pause()

        subs.show("dbdown")
        subprocess.run(["docker", "compose", "stop", "db"], check=True, capture_output=True)
        expect(page.get_by_role("alert")).to_contain_text("Desk unavailable", timeout=30000)
        expect(page.locator("#cancel-" + slot)).to_be_disabled()
        subs.show("dbdown_seen")
        subs.pause()
        subs.show("dbup")
        subprocess.run(["docker", "compose", "up", "-d", "--wait", "db"], check=True, capture_output=True)
        expect(page.get_by_role("alert")).to_have_count(0, timeout=30000)
        expect(page.locator("#cancel-" + slot)).to_be_enabled()
        subs.show("dbup_seen")
        subs.pause()
        # Not shown here: a paused delivery pipeline (docs/DEMO.md), a whole application
        # restart (make restart) and a killed Rust helper (test/resilience_test.exs).

        subs.show("reload")
        page.reload(wait_until="domcontentloaded")
        expect(page.locator(".phx-connected")).to_be_visible()
        expect(page.locator("#cancel-" + slot)).to_be_enabled()
        expect(page.locator("#cancel-" + rival)).to_be_enabled()
        expect(page.locator("#repeat")).to_have_count(0)
        # A reload clears the subtitle, so show it again on the new page.
        subs.redraw("reload")

        subs.show("cancel")
        page.locator("#cancel-" + slot).click()
        expect(page.locator("#reserve-" + slot)).to_be_visible()
        expect(page.locator("#timeline li").first).to_contain_text("Cancelled")
        expect(page.locator("#timeline li").first).to_contain_text("Delivered")
        subs.pause()
        # Leave the lab clean: release the window the helper tab booked.
        page.locator("#cancel-" + rival).click()
        expect(page.locator("#reserve-" + rival)).to_be_visible()
        subs.show("end")
        subs.hold()

        assert not errors, errors
        assert time.monotonic() - started < LIMIT, f"demo ran longer than {LIMIT} seconds"
        (video_dir / "timeline.json").write_text(json.dumps(subs.timeline, indent=2) + "\n")
        recorded = page.video
        helper = other.video
        context.close()  # the video files are written when the context closes
        target = video_dir / "demo.webm"
        Path(recorded.path()).replace(target)
        Path(helper.path()).unlink()  # the helper tab's recording is not part of the demo
        browser.close()
        print(target.resolve())


if __name__ == "__main__":
    main()
