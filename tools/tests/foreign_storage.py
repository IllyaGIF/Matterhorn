import argparse
import hashlib
import http.server
import pathlib
import subprocess
import tempfile
import threading

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 20
FOREIGN = b"MHIDB\x01\x00\x00" + (7).to_bytes(4, "little") + b"\x1c\xe9\xb6\xb9\xf3\x00\x09\x03"
PAGE = b"""<!doctype html>
<script>
const report = text => fetch("/report/" + encodeURIComponent(text));
(async () => {
    try {
        const visits = Number(localStorage.getItem("visits")) + 1;
        localStorage.setItem("visits", visits);
        const opened = await new Promise((resolve, reject) => {
            const request = indexedDB.open("notes", 1);
            request.onupgradeneeded = () => request.result.createObjectStore("notes").put("kept", "first");
            request.onsuccess = () => resolve(request.result);
            request.onerror = () => reject(request.error);
        });
        const note = await new Promise((resolve, reject) => {
            const request = opened.transaction("notes").objectStore("notes").get("first");
            request.onsuccess = () => resolve(request.result);
            request.onerror = () => reject(request.error);
        });
        report(`${visits} ${note}`);
    } catch (error) {
        report(`${error}`);
    }
})();
</script>
"""


def serve(reports, arrived):
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/report/"):
                reports.append(self.path[len("/report/"):].replace("%20", " "))
                arrived.set()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(PAGE if self.path == "/" else b"")

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", default=str(ROOT / "build/host/release/matterhorn"))
    binary = parser.parse_args().binary
    reports, arrived = [], threading.Event()
    server = serve(reports, arrived)
    address = f"http://127.0.0.1:{server.server_port}"
    with tempfile.TemporaryDirectory() as directory:
        for store in ("web-storage", "indexeddb"):
            folder = pathlib.Path(directory) / store
            folder.mkdir()
            (folder / hashlib.sha256(address.encode()).hexdigest()).write_bytes(FOREIGN)
        for _ in range(2):
            arrived.clear()
            subprocess.run([binary, address + "/", "--data", directory, "--timeout", "8"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=TIMEOUT)
            arrived.wait(1)
    server.shutdown()
    passed = reports == ["1 kept", "2 kept"]
    print("passed" if passed else f"failed: {reports}")
    raise SystemExit(not passed)


main()
