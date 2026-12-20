#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
"""A tiny local stand-in for the OSV batch endpoint, used by selftest.sh.

usage: osv_stub.py <port>

It knows one bad package: plug 1.3.0 has two advisories, served over two
pages so the paging code is exercised. Every other package is clean.
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer


def answer(query):
    pkg = query["package"]["name"]
    if pkg != "plug" or query.get("version") != "1.3.0":
        return {}
    if query.get("page_token") == "p2":
        return {"vulns": [{"id": "STUB-0002"}]}
    return {"vulns": [{"id": "STUB-0001"}], "next_page_token": "p2"}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        reply = json.dumps({"results": [answer(q) for q in body["queries"]]}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(reply)))
        self.end_headers()
        self.wfile.write(reply)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
