import base64
import datetime
import gzip
import http.server
import json
import ssl
import tempfile
import threading
import time
import urllib.parse
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

HERE = Path(__file__).resolve().parent
AUTHORITY = Path.home() / ".cache" / "wpt" / "tools" / "certs"
DROPPED = {"content-encoding", "content-length", "transfer-encoding", "connection", "content-security-policy", "content-security-policy-report-only",
           "strict-transport-security", "alt-svc", "link", "report-to", "nel", "keep-alive", "expect-ct", "clear-site-data"}
REDIRECTS = {301, 302, 303, 307, 308}


def key_of(address):
    return address.split("#")[0]


def loose_key(address):
    return address.split("#")[0].split("?")[0]


class Archive:
    def __init__(self, path):
        with gzip.open(path) as source:
            data = json.load(source)
        self.address = data["address"]
        self.time = data["time"]
        self.responses = data["responses"]
        self.loose = {}
        for address, response in self.responses.items():
            self.loose.setdefault(loose_key(address), response)

    @staticmethod
    def save(path, address, responses):
        with gzip.open(path, "wt", compresslevel=6) as target:
            json.dump({"address": address, "time": round(time.time() * 1000), "responses": responses}, target)

    def hosts(self):
        return {urllib.parse.urlsplit(address).hostname for address in self.responses}

    def find(self, address):
        return self.responses.get(key_of(address)) or self.loose.get(loose_key(address))


class Certificates:
    def __init__(self):
        self.authority = x509.load_pem_x509_certificate((AUTHORITY / "cacert.pem").read_bytes())
        self.signer = serialization.load_pem_private_key((AUTHORITY / "cacert.key").read_bytes(), b"web-platform-tests")
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.contexts = {}
        self.lock = threading.Lock()

    def context(self, host):
        with self.lock:
            if host not in self.contexts:
                self.contexts[host] = self.create(host)
            return self.contexts[host]

    def create(self, host):
        now = datetime.datetime.now(datetime.timezone.utc)
        certificate = (x509.CertificateBuilder()
                       .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, host[:60])]))
                       .issuer_name(self.authority.subject)
                       .public_key(self.key.public_key())
                       .serial_number(x509.random_serial_number())
                       .not_valid_before(now - datetime.timedelta(days=1))
                       .not_valid_after(now + datetime.timedelta(days=30))
                       .add_extension(x509.SubjectAlternativeName([x509.DNSName(host)]), False)
                       .sign(self.signer, hashes.SHA256()))
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        with tempfile.NamedTemporaryFile(suffix=".pem") as file:
            file.write(self.key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
            file.write(certificate.public_bytes(serialization.Encoding.PEM))
            file.flush()
            context.load_cert_chain(file.name)
        return context


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = 60

    def setup(self):
        if self.server.secure:
            self.request.settimeout(10)
            self.request = self.server.default.wrap_socket(self.request, server_side=True)
        super().setup()

    def respond(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        scheme = "https" if self.server.secure else "http"
        host = (self.headers.get("Host") or "").split(":")[0]
        address = "%s://%s%s" % (scheme, host, self.path)
        replay = self.server.replay
        origin = self.headers.get("Origin")
        response = replay.archive.find(address)
        if not response:
            if self.command == "OPTIONS" and origin:
                return self.write(204, [], b"", origin)
            replay.missing.append(address)
            return self.write(404, [], b"", origin)
        body = base64.b64decode(response["body"])
        headers = [(name, value) for name, value in response["headers"] if name.lower() not in DROPPED]
        kind = next((value for name, value in headers if name.lower() == "content-type"), "")
        document = self.headers.get("Sec-Fetch-Dest", "document") == "document" and key_of(address) == replay.document
        if document and "html" in kind:
            body = replay.inject(body)
        self.write(response["status"], headers, body, origin)

    def write(self, status, headers, body, origin):
        self.send_response_only(status)
        for name, value in headers:
            if name.lower().startswith("access-control-"):
                continue
            for part in value.split("\n"):
                self.send_header(name, part)
        self.send_header("Access-Control-Allow-Origin", origin or "*")
        self.send_header("Access-Control-Allow-Headers", self.headers.get("Access-Control-Request-Headers", "*"))
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, PATCH, OPTIONS")
        if origin:
            self.send_header("Access-Control-Allow-Credentials", "true")
        if status not in (204, 304):
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD" and status not in (204, 304):
            self.wfile.write(body)

    do_GET = do_POST = do_HEAD = do_OPTIONS = do_PUT = do_DELETE = do_PATCH = respond

    def log_message(self, *arguments):
        pass


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 256

    def __init__(self, port, replay, secure):
        super().__init__(("127.0.0.1", port), Handler)
        self.replay = replay
        self.secure = secure
        if secure:
            self.default = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            self.default.sni_callback = self.choose

    def choose(self, connection, host, _):
        if not host:
            return ssl.ALERT_DESCRIPTION_UNRECOGNIZED_NAME
        connection.context = self.replay.certificates.context(host)
        return None

    def handle_error(self, request, address):
        pass


class Replay:
    def __init__(self):
        self.certificates = Certificates()
        self.script = (HERE / "layout.js").read_bytes()
        self.archive = None
        self.document = ""
        self.missing = []
        for port, secure in ((80, False), (443, True)):
            threading.Thread(target=Server(port, self, secure).serve_forever, daemon=True).start()

    def open(self, archive):
        self.archive = archive
        self.missing = []
        address = key_of(archive.address)
        for _ in range(10):
            response = archive.find(address)
            location = next((value for name, value in response["headers"] if name.lower() == "location"), None) if response else None
            if not location or response["status"] not in REDIRECTS:
                break
            address = key_of(urllib.parse.urljoin(address, location))
        self.document = address

    def inject(self, body):
        script = b"<script>{const recordedTime = %d;" % self.archive.time + self.script + b"}" + b"document.currentScript.remove();</script>"
        lowered = body[:20000].lower()
        for tag in (b"<head", b"<html"):
            start = lowered.find(tag)
            while start >= 0 and lowered[start + len(tag):start + len(tag) + 1] not in (b">", b" ", b"\n", b"\t", b"\r"):
                start = lowered.find(tag, start + 1)
            if start >= 0:
                end = body.find(b">", start) + 1
                return body[:end] + script + body[end:]
        return script + body
