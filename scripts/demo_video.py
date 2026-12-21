# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Optional local demonstration video. Walks the story in docs/DEMO.md in one browser window.

Same environment as browser_smoke.py (CHROMIUM, SC_PORT, SC_LAB_DIR) plus VIDEO_DIR, the
folder that receives demo.webm. Every step asserts what it shows, so a wrong video fails.

Captions: each step puts a fixed-position div at the top of the page with page.evaluate and
plain textContent. The page policy is script-src 'self', which blocks inline scripts and
eval from the page itself. Playwright's evaluate and add_init_script run through the
DevTools protocol, not as inline scripts in the page, so the policy does not stop them.
"""
import base64
import hashlib
import os
import subprocess
import sys
import time
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

url = "https://localhost:" + os.getenv("SC_PORT", "4010")
lab = Path(os.getenv("SC_LAB_DIR") or Path(__file__).resolve().parent.parent / ".lab")
video_dir = os.getenv("VIDEO_DIR")
if not video_dir:
    sys.exit("VIDEO_DIR is not set. Give a folder for the video, for example: VIDEO_DIR=artifacts/video make video")
video_dir = Path(video_dir)
video_dir.mkdir(parents=True, exist_ok=True)
PAUSE = 2500  # milliseconds a viewer needs to read a caption and see the result
LIMIT = 150  # seconds, whole run, the database restart included


def page_key_hash():
    """Hash of the page certificate's public key, in the form Chromium wants.

    The browser then trusts exactly this one key and nothing else. We do not
    switch certificate checking off.
    """
    pem = (lab / "page.crt").read_bytes()
    pub = subprocess.run(["openssl", "x509", "-noout", "-pubkey"], input=pem, capture_output=True, check=True).stdout
    der = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "der"], input=pub, capture_output=True, check=True).stdout
    return base64.b64encode(hashlib.sha256(der).digest()).decode()


def caption(page, text):
    """Fixed-position caption at the top of the page. Plain textContent, never innerHTML."""
    page.evaluate(
        """(text) => {
            let box = document.getElementById("demo-caption");
            if (!box) {
                box = document.createElement("div");
                box.id = "demo-caption";
                box.style.cssText = "position:fixed;top:0;left:0;right:0;z-index:2147483647;" +
                    "padding:10px 16px;background:#111;color:#fff;font:600 20px sans-serif;text-align:center";
                document.body.appendChild(box);
            }
            box.textContent = text;
        }""",
        text,
    )
    page.wait_for_timeout(PAUSE)


def connect(page):
    page.goto(url, wait_until="domcontentloaded")
    expect(page.locator(".phx-connected")).to_be_visible()


started = time.monotonic()
with sync_playwright() as runner:
    browser = runner.chromium.launch(
        executable_path=os.getenv("CHROMIUM"),
        args=["--ignore-certificate-errors-spki-list=" + page_key_hash()],
    )
    size = {"width": 1280, "height": 800}
    context = browser.new_context(viewport=size, record_video_dir=str(video_dir), record_video_size=size)
    errors = []
    page = context.new_page()
    # A second tab plays "someone else". It is a helper and is not the story.
    other = context.new_page()
    for tab in (page, other):
        tab.on("pageerror", lambda err: errors.append(str(err)))
        tab.on("console", lambda msg: errors.append(msg.text) if msg.type == "error" else None)
    connect(other)
    connect(page)
    # Start from the page and its own first available window (same lookup as browser_smoke.py).
    available = page.locator('[id^="reserve-"]')
    expect(available.first).to_be_enabled()
    ids = [available.nth(i).get_attribute("id").split("-")[-1] for i in range(2)]
    slot, rival = ids[0], ids[1]

    caption(page, "Local lab, synthetic data: three services, twelve windows")
    expect(page.locator("#service-documents")).to_have_attribute("aria-pressed", "true")
    expect(page.locator("#counts")).to_be_visible()

    caption(page, "1. Book a window")
    page.locator("#reserve-" + slot).click()
    expect(page.locator("#cancel-" + slot)).to_be_visible()
    expect(page.locator("#feedback")).to_contain_text("Reserved")
    caption(page, "2. The confirmation is delivered")
    expect(page.locator("#timeline li").first).to_contain_text("Delivered")

    caption(page, "3. Another tab books a window first; a late click from this page is refused")
    # Keep a copy of this page's own valid Reserve button, as a tab that has not caught up would have.
    page.evaluate(
        "(id) => { window.__stale = document.getElementById(id).cloneNode(true); }",
        "reserve-" + rival,
    )
    other.locator("#reserve-" + rival).click()
    expect(page.locator("#cancel-" + rival)).to_be_visible()
    page.wait_for_timeout(PAUSE)
    page.evaluate("() => document.getElementById('console').appendChild(window.__stale)")
    page.locator("#reserve-" + rival).click()
    expect(page.locator("#feedback")).to_contain_text("Someone else just reserved this window")
    expect(page.locator("#cancel-" + rival)).to_be_visible()
    page.wait_for_timeout(PAUSE)

    caption(page, "4. A repeated request is recognised: one booking, one event")
    page.locator("#repeat").click()
    expect(page.locator("#feedback")).to_contain_text("Repeat recognized")
    page.wait_for_timeout(PAUSE)

    caption(page, "5. The database stops: the desk says so and refuses to guess")
    subprocess.run(["docker", "compose", "stop", "db"], check=True, capture_output=True)
    expect(page.get_by_role("alert")).to_contain_text("Desk unavailable", timeout=30000)
    expect(page.locator("#cancel-" + slot)).to_be_disabled()
    page.wait_for_timeout(PAUSE)
    caption(page, "6. The database is back: the desk recovers by itself")
    subprocess.run(["docker", "compose", "up", "-d", "--wait", "db"], check=True, capture_output=True)
    expect(page.get_by_role("alert")).to_have_count(0, timeout=30000)
    expect(page.locator("#cancel-" + slot)).to_be_enabled()
    page.wait_for_timeout(PAUSE)
    # Not shown here: a paused delivery pipeline (docs/DEMO.md), a whole application
    # restart (make restart) and a killed Rust helper (test/resilience_test.exs).

    caption(page, "7. Reload: the database remembers the bookings")
    page.reload(wait_until="domcontentloaded")
    expect(page.locator(".phx-connected")).to_be_visible()
    expect(page.locator("#cancel-" + slot)).to_be_enabled()
    expect(page.locator("#cancel-" + rival)).to_be_enabled()
    expect(page.locator("#repeat")).to_have_count(0)
    # A reload clears the caption, so show it again on the new page.
    caption(page, "7. After the reload, both bookings are still there")

    caption(page, "8. Cancel: the window opens again and the cancellation is delivered")
    page.locator("#cancel-" + slot).click()
    expect(page.locator("#reserve-" + slot)).to_be_visible()
    expect(page.locator("#timeline li").first).to_contain_text("Cancelled")
    expect(page.locator("#timeline li").first).to_contain_text("Delivered")
    page.wait_for_timeout(PAUSE)
    # Leave the lab clean: release the window the helper tab booked.
    page.locator("#cancel-" + rival).click()
    expect(page.locator("#reserve-" + rival)).to_be_visible()
    caption(page, "Done. One winner per window, repeats safe, state survives")

    assert not errors, errors
    assert time.monotonic() - started < LIMIT, f"demo ran longer than {LIMIT} seconds"
    recorded = page.video
    helper = other.video
    context.close()  # the video files are written when the context closes
    target = video_dir / "demo.webm"
    Path(recorded.path()).replace(target)
    Path(helper.path()).unlink()  # the helper tab's recording is not part of the demo
    browser.close()
    print(target.resolve())
