"""Serve the design folder on 127.0.0.1:4173 with caching off, so edits show on reload.

Run:  python3 -I design/tools/serve.py   then open http://127.0.0.1:4173/prototype/
"""

import functools
import http.server
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class NoCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


if __name__ == "__main__":
    handler = functools.partial(NoCache, directory=str(ROOT))
    http.server.ThreadingHTTPServer(("127.0.0.1", 4173), handler).serve_forever()
