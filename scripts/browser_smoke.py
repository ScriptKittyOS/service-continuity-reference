# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Optional local QA. Uses two fresh browser contexts and one idle slot."""
import base64
import hashlib
import os
import subprocess
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

url = "https://localhost:" + os.getenv("SC_PORT", "4010")
lab = Path(os.getenv("SC_LAB_DIR") or Path(__file__).resolve().parent.parent / ".lab")


def page_key_hash():
    """Hash of the page certificate's public key, in the form Chromium wants.

    The browser then trusts exactly this one key and nothing else. We do not
    switch certificate checking off.
    """
    pem = (lab / "page.crt").read_bytes()
    pub = subprocess.run(["openssl", "x509", "-noout", "-pubkey"], input=pem, capture_output=True, check=True).stdout
    der = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "der"], input=pub, capture_output=True, check=True).stdout
    return base64.b64encode(hashlib.sha256(der).digest()).decode()


with sync_playwright() as runner:
    browser = runner.chromium.launch(
        executable_path=os.getenv("CHROMIUM"),
        args=["--ignore-certificate-errors-spki-list=" + page_key_hash()],
    )
    desk = browser.new_page(viewport={"width": 1360, "height": 940})
    phone = browser.new_page(viewport={"width": 390, "height": 844})
    errors = []
    for page in (desk, phone):
        page.on("pageerror", lambda err: errors.append(str(err)))
        # A blocked script or style shows up here, so a too-strict policy cannot hide.
        page.on("console", lambda msg: errors.append(msg.text) if msg.type == "error" else None)
        page.goto(url, wait_until="domcontentloaded")
        expect(page.locator(".phx-connected")).to_be_visible()
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth")
    available = desk.locator('[id^="reserve-"]').first
    expect(available).to_be_enabled()
    slot = available.get_attribute("id").split("-")[-1]
    available.click()
    expect(phone.locator("#cancel-" + slot)).to_be_visible()
    expect(desk.locator("#timeline li").first).to_contain_text("Delivered")
    desk.locator("#repeat").click()
    expect(desk.locator("#feedback")).to_contain_text("Repeat recognized")
    if os.getenv("SCREEN_DIR"):
        for page, name in [(desk,"desktop"), (phone,"mobile")]:
            page.screenshot(path=f"{os.environ['SCREEN_DIR']}/{name}.png", full_page=True)
    phone.reload()
    expect(phone.locator("#cancel-" + slot)).to_be_enabled()
    phone.locator("#cancel-" + slot).click()
    expect(desk.locator("#reserve-" + slot)).to_be_visible()
    expect(desk.locator("#timeline li").first).to_contain_text("Cancelled")
    assert not errors, errors
    print("PASS connected desktop + mobile, booking, delivery, replay, reload, cancellation")
    browser.close()
