#!/usr/bin/env python3
"""Local JSON-RPC failover proxy for read-only Mainnet fork tests.

Forwards JSON-RPC bodies unchanged, starts each request on the next configured
endpoint, and retries another endpoint on rate-limit or upstream errors. It
never logs the configured endpoint URLs.
"""
import itertools
import os
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("RPC_PROXY_PORT", "8545"))


def configured_endpoints():
    endpoints = []
    for key in ("ETH_RPC_URL", "FORK_RPC_URL"):
        value = (os.environ.get(key) or "").strip()
        if value and value not in endpoints:
            endpoints.append(value)
    for value in (os.environ.get("PUBLIC_ARCHIVE_RPCS") or "").split():
        value = value.strip()
        if value and value not in endpoints:
            endpoints.append(value)
    return endpoints


ENDPOINTS = configured_endpoints()
if not ENDPOINTS:
    raise SystemExit("no RPC endpoints configured")

LOCK = threading.Lock()
COUNTER = itertools.count()


def request_order():
    with LOCK:
        start = next(COUNTER)
    total = len(ENDPOINTS)
    return [ENDPOINTS[(start + i) % total] for i in range(total)]


def rate_limited(status, body):
    if status in (403, 429, 500, 502, 503, 504) or not body:
        return True
    text = body.decode("utf-8", "replace").lower()
    if '"jsonrpc"' not in text:
        return True
    return any(
        token in text
        for token in (
            "rate limit",
            "too many requests",
            "upgrade to paid",
            "cu limit exceeded",
            "too fast",
            "traffic is too high",
        )
    )


def forward(body):
    last_status = 502
    last_body = b""
    last_type = "application/json"
    for attempt in range(2):
        for url in request_order():
            request = urllib.request.Request(
                url,
                data=body,
                method="POST",
                headers={"content-type": "application/json", "user-agent": "ewb-rpc-failover/1.0"},
            )
            try:
                with urllib.request.urlopen(request, timeout=45) as response:
                    status = response.status
                    response_body = response.read()
                    content_type = response.headers.get("content-type", "application/json")
            except urllib.error.HTTPError as error:
                status = error.code
                response_body = error.read()
                content_type = error.headers.get("content-type", "application/json") if error.headers else "application/json"
            except Exception:
                status = 502
                response_body = b""
                content_type = "application/json"
            last_status, last_body, last_type = status, response_body, content_type
            if status == 200 and not rate_limited(status, response_body):
                return status, response_body, content_type
        if attempt == 0:
            time.sleep(0.5)
    return last_status, last_body, last_type


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def do_GET(self):
        body = b"ok\n"
        self.send_response(200)
        self.send_header("content-type", "text/plain")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        try:
            length = int(self.headers.get("content-length", "0"))
        except ValueError:
            length = 0
        body = self.rfile.read(length)
        status, response_body, content_type = forward(body)
        self.send_response(status if status >= 200 else 502)
        self.send_header("content-type", content_type)
        self.send_header("content-length", str(len(response_body)))
        self.end_headers()
        self.wfile.write(response_body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("content-length", "0")
        self.end_headers()


if __name__ == "__main__":
    class Server(ThreadingHTTPServer):
        allow_reuse_address = True
        daemon_threads = True
        request_queue_size = 128

    Server(("127.0.0.1", PORT), Handler).serve_forever()
