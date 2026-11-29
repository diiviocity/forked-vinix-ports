"""Exercise the BusyBox wget TLS helper against a private local peer."""

import os
import socket
import ssl
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path


def make_cert(name):
    subprocess.run(
        ["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt",
         "ec_paramgen_curve:P-256", "-nodes", "-days", "1",
         "-subj", f"/CN={name}", "-addext", f"subjectAltName=DNS:{name}",
         "-keyout", f"{name}.key", "-out", f"{name}.crt"],
        check=True, capture_output=True,
    )


def serve(connection, context, expect_success):
    connection.settimeout(8)
    try:
        with context.wrap_socket(connection, server_side=True) as peer:
            if not expect_success:
                raise AssertionError("client accepted the invalid peer")
            with peer.makefile("rb") as data:
                assert data.readline() == b"ping\n"
            peer.sendall(b"pong\n")
            # Send close_notify. The one-shot client may exit without replying.
            try:
                peer.unwrap().close()
            except ssl.SSLEOFError:
                pass
    except ssl.SSLError:
        if expect_success:
            raise
    finally:
        connection.close()


def check(context, hostname, trust, expect_success):
    client, server = socket.socketpair()
    with client, ThreadPoolExecutor(max_workers=1) as pool:
        task = pool.submit(serve, server, context, expect_success)
        try:
            result = subprocess.run(
                ["vinix-run", "./ssl_client", "-s", str(client.fileno()), "-n", hostname],
                input=b"ping\n", capture_output=True, pass_fds=(client.fileno(),),
                env={**os.environ, "SSL_CERT_FILE": str(Path(trust).resolve()),
                     "SSL_CERT_DIR": str(Path("empty-certs").resolve())},
                timeout=10,
            )
        finally:
            client.close()
        task.result(timeout=10)
    if expect_success:
        assert result.returncode == 0 and result.stdout == b"pong\n", result.stderr
    else:
        assert result.returncode != 0 and b"certificate verify failed" in result.stderr, result.stderr


make_cert("vinix.test")
make_cert("other.test")
Path("empty-certs").mkdir()
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain("vinix.test.crt", "vinix.test.key")
check(context, "vinix.test.", "vinix.test.crt", True)
check(context, "wrong.test", "vinix.test.crt", False)
check(context, "vinix.test", "other.test.crt", False)
