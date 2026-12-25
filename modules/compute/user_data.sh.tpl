#!/bin/bash
set -euo pipefail

# Demo workload for FortressVPC: a tiny status page and /health endpoint on the application
# port. It uses the Python 3 runtime already present on Amazon Linux 2023, so no internet
# access, package install, or NAT gateway is required. It does not connect to RDS.
install -d -m 0755 /opt/fortressvpc

cat > /opt/fortressvpc/demo.py <<'PY'
"""Minimal HTTP service used as an ALB target for the FortressVPC lab."""
import html
import os
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("APP_PORT", "8080"))
HOSTNAME = html.escape(socket.gethostname())

PAGE = f"""<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>FortressVPC demo</title></head>
<body>
  <h1>FortressVPC demo service</h1>
  <p>Instance: <code>{HOSTNAME}</code></p>
  <p>ALB health check: <a href="/health">/health</a></p>
</body>
</html>
"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/health":
            self._respond(200, "text/plain; charset=utf-8", b"ok\n")
        elif path == "/":
            self._respond(200, "text/html; charset=utf-8", PAGE.encode("utf-8"))
        else:
            self._respond(404, "text/plain; charset=utf-8", b"not found\n")

    def _respond(self, status, content_type, body):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} - {fmt % args}", flush=True)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
PY

cat > /etc/systemd/system/fortressvpc-demo.service <<UNIT
[Unit]
Description=FortressVPC demo HTTP health service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment=APP_PORT=${app_port}
Environment=PYTHONUNBUFFERED=1
ExecStart=/usr/bin/python3 /opt/fortressvpc/demo.py
Restart=always
RestartSec=2
DynamicUser=yes
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX

[Install]
WantedBy=multi-user.target
UNIT

chmod 0644 /opt/fortressvpc/demo.py /etc/systemd/system/fortressvpc-demo.service

systemctl daemon-reload
systemctl enable --now fortressvpc-demo.service
systemctl enable --now amazon-ssm-agent.service || true
