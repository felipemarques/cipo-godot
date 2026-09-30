#!/usr/bin/env python3
"""Serve the web export (build/web) over HTTPS on the local network.

Away from localhost, browsers only run Godot web games in a secure context, so plain HTTP will not
do. A self-signed certificate for this machine's addresses is made on the first run
(build/cert); each browser warns about it once ("Advanced → Proceed").

    python3 tools/serve_web.py [port]      (default 8060)
"""
import http.server
import os
import socket
import ssl
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB = os.path.join(ROOT, "build", "web")
CERT = os.path.join(ROOT, "build", "cert")
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8060


def addresses():
    ips = {"127.0.0.1"}
    try:
        out = subprocess.run(["hostname", "-I"], capture_output=True, text=True).stdout
        ips.update(a for a in out.split() if "." in a)
    except OSError:
        pass
    return sorted(ips)


def certificate():
    crt, key = os.path.join(CERT, "server.crt"), os.path.join(CERT, "server.key")
    if not os.path.exists(crt):
        os.makedirs(CERT, exist_ok=True)
        san = ",".join(["DNS:localhost", "DNS:" + socket.gethostname()] + ["IP:" + a for a in addresses()])
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "825",
                        "-keyout", key, "-out", crt, "-subj", "/CN=Cipo Livre local", "-addext", "subjectAltName=" + san],
                       check=True, capture_output=True)
    return crt, key


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".apk": "application/vnd.android.package-archive"}

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WEB, **kwargs)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    crt, key = certificate()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(crt, key)
    server = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    server.socket = ctx.wrap_socket(server.socket, server_side=True)
    for a in addresses():
        print(f"https://{a}:{PORT}/")
    server.serve_forever()
