#!/usr/bin/env python3
"""Test a curl executable on RootHide. No install, external requests opt-in."""
import argparse
import gzip
import os
from pathlib import Path
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

MANIFEST = Path(__file__).resolve().parents[2] / "packages/curl/versions"
VERSION = dict(line.split("=", 1) for line in MANIFEST.read_text().splitlines() if "=" in line)["VERSION"]

PLAIN = b"curl-check\n" * 32
ENCODED = {
    "gzip": gzip.compress(PLAIN),
    "br": bytes.fromhex("1b5f0100041c727ef22ba5515bb50a631564f2d5f00300"),
    "zstd": bytes.fromhex("28b52ffd606000950000586375726c2d636865636b0a010052568b17"),
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def respond(self, data, encoding=None):
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        if encoding:
            self.send_header("Content-Encoding", encoding)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        encoding = self.path.lstrip("/")
        if encoding in ENCODED:
            self.respond(ENCODED[encoding], encoding)
        elif self.path.startswith("http://"):
            self.respond(self.headers["Host"].encode())
        else:
            self.respond(PLAIN)

    def do_PUT(self):
        self.respond(self.rfile.read(int(self.headers["Content-Length"])))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", nargs="?", default="/usr/bin/curl")
    parser.add_argument("--online", action="store_true")
    parser.add_argument("--version", default=VERSION)
    opts = parser.parse_args()
    env = {k: v for k, v in os.environ.items()
           if not k.lower().endswith("_proxy") and k not in (
               "CURL_CA_BUNDLE", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_HOME")}

    def curl(*args, expected=0):
        result = subprocess.run(
            [opts.binary, "-q", "-fsS", "--max-time", "20", *args],
            env=env, capture_output=True, timeout=25)
        if result.returncode != expected:
            raise RuntimeError(f"curl returned {result.returncode}: {result.stderr.decode(errors='replace')}")
        return result.stdout

    version = curl("-V").decode()
    print(version, flush=True)
    assert version.startswith(f"curl {opts.version} ")
    assert f"libcurl/{opts.version} " in version
    for field, required in [
        ("Protocols:", "http https ftp ftps scp sftp file"),
        ("Features:", "SSL HTTP2 HTTPS-proxy IPv6 AsynchDNS IDN libz brotli zstd"),
    ]:
        flags = next(line.split() for line in version.splitlines() if line.startswith(field))
        missing = set(required.split()) - set(flags)
        assert not missing, missing

    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = f"http://127.0.0.1:{server.server_port}"
            for kind in ENCODED:
                assert curl("--compressed", url + "/" + kind) == PLAIN, kind
            assert curl("-x", url, "http://bücher.invalid/") == b"xn--bcher-kva.invalid"
            with tempfile.TemporaryDirectory(dir="/var/mobile") as td:
                path = Path(td) / "测试 file"
                curl("-o", path, url)
                assert path.read_bytes() == PLAIN
                assert curl("-T", path, url + "/upload") == PLAIN
                assert curl("-T", path.resolve(), url + "/upload") == PLAIN
        finally:
            server.shutdown()
            thread.join()
    print("PASS: gzip, brotli, zstd, proxy, IDN, upload and download", flush=True)

    if opts.online:
        url = "https://curl.se/"
        result = curl("--http2", "-o", "/dev/null", "-w",
                      "%{http_code} %{http_version} %{ssl_verify_result}", url)
        assert result == b"200 2 0", result
        curl("--cacert", "/dev/null", "-o", "/dev/null", url, expected=77)
        print("PASS: HTTPS, HTTP/2 and invalid CA rejection")


if __name__ == "__main__":
    main()
