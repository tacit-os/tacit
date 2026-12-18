"""Serve deterministic image-cache and origin replies over a private test socket."""
import base64
from http.server import BaseHTTPRequestHandler
from socketserver import ThreadingMixIn, UnixStreamServer
import sys
import time
from urllib.parse import parse_qs, urlsplit


GIF = base64.b64decode("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        target = urlsplit(self.path)
        origin_url = parse_qs(target.query).get("url", [""])[0]
        origin = urlsplit(origin_url)
        kind = origin.path.removeprefix("/")
        if not target.path.startswith("/v1/messages/") or origin.netloc != "images.example.invalid":
            self.send_error(404)
            return
        cache_only = self.headers.get("Cache-Control") == "only-if-cached"
        if cache_only and kind != "cached":
            time.sleep(0.2)
            self.send_response(504)
            self.send_header("X-Mail-Image-Origin-Allowed", str(kind.startswith("allow-")).lower())
            self.end_headers()
            return
        if kind == "allow-slow":
            time.sleep(1)
        if kind == "allow-broken":
            self.send_error(502)
            return
        self.send_response(200)
        self.send_header("Content-Type", "image/gif")
        self.send_header("Content-Length", str(len(GIF)))
        self.end_headers()
        try:
            self.wfile.write(GIF)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, *_):
        pass


class Server(ThreadingMixIn, UnixStreamServer):
    daemon_threads = True

    def handle_error(self, request, address):
        if not isinstance(sys.exc_info()[1], (BrokenPipeError, ConnectionResetError)):
            super().handle_error(request, address)


with Server(sys.argv[1], Handler) as server:
    server.serve_forever()
