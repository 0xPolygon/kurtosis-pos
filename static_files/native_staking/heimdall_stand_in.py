"""Stand-in for the two Heimdall queries Polygon-native staking adds for Bor.

It answers the two record queries from one JSON file, read on every request, and forwards every other
request to a real Heimdall. It listens on one port per Heimdall so each Bor node
keeps its own upstream, while every node gets the same records.

Environment:
  UPSTREAMS     comma-separated "<listen port>=<heimdall url>" pairs
  RECORDS_FILE  optional JSON file: {"validator_status": [...], "participation_reports": [...]}
"""

import json
import os
import sys
import threading
import urllib.error
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

RECORD_PATHS = {
    "/stake/validator-status/time": "validator_status",
    "/stake/participation-reports/time": "participation_reports",
}
DEFAULT_LIMIT = 50
HOP_BY_HOP = {"connection", "keep-alive", "transfer-encoding", "content-length", "host"}


def parse_time(value):
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed


def select_records(records, query):
    """Same contract as clerk/time: ID at or above from_id, time before to_time, in ID order."""
    from_id = int(query.get("from_id", ["1"])[0])
    limit = int(query.get("pagination.limit", [str(DEFAULT_LIMIT)])[0])
    to_time = query.get("to_time", [None])[0]
    cutoff = parse_time(to_time) if to_time else None

    selected = [
        r
        for r in records
        if int(r["id"]) >= from_id
        and (cutoff is None or parse_time(r["record_time"]) < cutoff)
    ]
    selected.sort(key=lambda r: int(r["id"]))
    return selected[:limit]


def load_records(path):
    records = {key: [] for key in RECORD_PATHS.values()}
    if path:
        with open(path) as f:
            loaded = json.load(f)
        for key in records:
            records[key] = loaded.get(key, [])
    return records


def make_handler(upstream, records_file):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self):
            url = urlsplit(self.path)
            key = RECORD_PATHS.get(url.path.rstrip("/"))
            if key is None:
                self.forward()
                return
            try:
                # Read on every request, so records added to the file show up without a restart.
                records = load_records(records_file)
                body = {key: select_records(records[key], parse_qs(url.query))}
                self.reply(200, json.dumps(body).encode())
            except (ValueError, KeyError, OSError) as err:
                self.reply(400, json.dumps({"message": str(err)}).encode())

        def do_POST(self):
            self.forward()

        def forward(self):
            length = int(self.headers.get("Content-Length") or 0)
            data = self.rfile.read(length) if length else None
            headers = {
                k: v for k, v in self.headers.items() if k.lower() not in HOP_BY_HOP
            }
            request = urllib.request.Request(
                upstream + self.path, data=data, headers=headers, method=self.command
            )
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    self.reply(response.status, response.read(), response.headers)
            except urllib.error.HTTPError as err:
                self.reply(err.code, err.read(), err.headers)
            except (urllib.error.URLError, OSError) as err:
                self.reply(502, json.dumps({"message": str(err)}).encode())

        def reply(self, status, body, headers=None):
            self.send_response(status)
            content_type = "application/json"
            if headers is not None and headers.get("Content-Type"):
                content_type = headers.get("Content-Type")
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, fmt, *args):
            if urlsplit(self.path).path.rstrip("/") in RECORD_PATHS:
                sys.stderr.write("%s %s\n" % (self.address_string(), fmt % args))

    return Handler


def parse_upstreams(value):
    upstreams = {}
    for pair in value.split(","):
        port, _, url = pair.strip().partition("=")
        upstreams[int(port)] = url.rstrip("/")
    return upstreams


def main():
    upstreams = parse_upstreams(os.environ["UPSTREAMS"])
    records_file = os.environ.get("RECORDS_FILE")
    records = load_records(records_file)
    servers = [
        ThreadingHTTPServer(("0.0.0.0", port), make_handler(url, records_file))
        for port, url in upstreams.items()
    ]
    for server in servers[1:]:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    print(
        "serving %d validator status records and %d participation reports for %s"
        % (
            len(records["validator_status"]),
            len(records["participation_reports"]),
            upstreams,
        ),
        flush=True,
    )
    servers[0].serve_forever()


if __name__ == "__main__":
    main()
