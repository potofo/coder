#!/usr/bin/env python3
"""Single sign-on helper for Dify Community Edition running in a Coder workspace.

The workspace app is shared with its owner only, so whoever reaches this service
is the workspace owner. GET /sso/login signs in to Dify as the owner's account
(SSO_UPN) with the password kept in SSO_SECRET_FILE and hands the session
cookies that Dify returns to the browser. The identity is fixed when the
workspace is built and is never taken from the request.

Standard library only, so it runs on the stock python image.
"""

import base64
import html
import http.client
import http.server
import json
import os
import urllib.parse

DIFY_HOST = os.environ.get("SSO_DIFY_HOST", "nginx")
DIFY_PORT = int(os.environ.get("SSO_DIFY_PORT", "80"))
LISTEN_PORT = int(os.environ.get("SSO_LISTEN_PORT", "8090"))
SECRET_FILE = os.environ.get("SSO_SECRET_FILE", "/run/dify-sso/admin.json")
UPN = os.environ.get("SSO_UPN", "").strip().lower()
DEFAULT_NEXT = "/apps"


def dify_login(email: str, password: str):
    """Signs in to the Dify console API and returns (status, Set-Cookie values)."""
    body = json.dumps(
        {
            "email": email,
            # The console sends the password Base64-encoded (decrypt_password_field).
            "password": base64.b64encode(password.encode()).decode(),
            "remember_me": True,
        }
    )
    conn = http.client.HTTPConnection(DIFY_HOST, DIFY_PORT, timeout=20)
    try:
        conn.request("POST", "/console/api/login", body=body, headers={"Content-Type": "application/json"})
        resp = conn.getresponse()
        resp.read()
        cookies = [v for k, v in resp.getheaders() if k.lower() == "set-cookie"]
        return resp.status, cookies
    finally:
        conn.close()


def safe_next(query: str) -> str:
    """Returns a same-site path to continue to, or the default."""
    target = urllib.parse.parse_qs(query).get("next", [DEFAULT_NEXT])[0]
    if not target.startswith("/") or target.startswith("//") or "\\" in target:
        return DEFAULT_NEXT
    return target


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "dify-sso"
    sys_version = ""

    def do_GET(self):
        parts = urllib.parse.urlsplit(self.path)
        if parts.path == "/sso/healthz":
            self.page(200, "ok")
        elif parts.path == "/sso/login":
            self.login(safe_next(parts.query))
        else:
            self.page(404, "Not found.")

    def login(self, next_path: str):
        if not UPN:
            self.page(503, "Single sign-on is not configured for this workspace (no owner identity).")
            return
        try:
            with open(SECRET_FILE, encoding="utf-8") as f:
                secret = json.load(f)
        except (OSError, ValueError):
            self.page(503, "Single sign-on is not ready yet. Wait for the workspace to finish starting, then open Dify again.")
            return
        email = str(secret.get("email", "")).lower()
        if email != UPN:
            self.page(
                409,
                "The Dify account of this workspace does not belong to the workspace owner, "
                "so single sign-on is disabled. Sign in with the Dify account instead.",
            )
            return
        try:
            status, cookies = dify_login(email, str(secret.get("password", "")))
        except OSError:
            self.page(502, "Dify is not reachable. Wait for the workspace to finish starting, then open Dify again.")
            return
        if status != 200 or not cookies:
            self.page(502, f"Dify did not accept the single sign-on (HTTP {status}).")
            return
        self.send_response(302)
        self.send_header("Location", next_path)
        self.send_header("Cache-Control", "no-store")
        for cookie in cookies:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()

    def page(self, code: int, message: str):
        body = (
            "<!doctype html><meta charset=utf-8><title>Dify sign-in</title>"
            f"<p>{html.escape(message)}</p><p><a href=/signin>Open the Dify sign-in page</a></p>"
        ).encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        # Log the path without the query string.
        path = urllib.parse.urlsplit(self.path).path if hasattr(self, "path") else "-"
        print(f"{self.command if hasattr(self, 'command') else '-'} {path} -> {args[1] if len(args) > 1 else '-'}", flush=True)


if __name__ == "__main__":
    print(f"dify-sso listening on :{LISTEN_PORT}, owner identity {'set' if UPN else 'missing'}", flush=True)
    http.server.ThreadingHTTPServer(("0.0.0.0", LISTEN_PORT), Handler).serve_forever()
