"""Verify target curl features and perform an offline HTTPS transfer."""

from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import os
import ssl
import subprocess
from threading import Thread


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        payload = b"Vinix curl\n"
        self.send_response(200)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


curl = ["vinix-run", "--library-path", "lib/.libs", "src/.libs/curl", "--disable"]
version = subprocess.check_output(curl + ["--version"], text=True)
for feature in ["OpenSSL/", "zlib/", "brotli/", "zstd/", "c-ares/", "libidn2/",
                "libpsl/", "nghttp2/", "HTTPS-proxy", "HTTP2"]:
    assert feature in version, (feature, version)

subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt",
                "ec_paramgen_curve:P-256", "-nodes", "-days", "1", "-subj",
                "/CN=vinix.test", "-addext", "subjectAltName=DNS:vinix.test",
                "-keyout", "server.key", "-out", "server.crt"],
               check=True, capture_output=True)
with HTTPServer(("127.0.0.1", 0), Handler) as server:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain("server.crt", "server.key")
    server.socket = context.wrap_socket(server.socket, server_side=True)
    worker = Thread(target=server.serve_forever)
    worker.start()
    try:
        test_ca = Path("server.crt").resolve()
        system_ca = Path(os.environ["VPAC_MAKEPKG_ROOT"]) / "etc/ssl/certs/ca-certificates.crt"
        for name, ca, expected in [("vinix.test", test_ca, 0), ("wrong.test", test_ca, 60),
                                   ("vinix.test", system_ca, 60)]:
            port = server.server_port
            result = subprocess.run(
                curl + ["--silent", "--show-error", "--noproxy", "*", "--max-time", "6",
                        "--cacert", str(ca),
                        "--resolve", f"{name}:{port}:127.0.0.1", f"https://{name}:{port}/"],
                capture_output=True, timeout=10,
            )
            assert result.returncode == expected, (result.returncode, result.stderr)
            if expected == 0:
                assert result.stdout == b"Vinix curl\n", result.stdout
    finally:
        server.shutdown()
        worker.join()
