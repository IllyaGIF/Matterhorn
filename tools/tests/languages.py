import argparse
import http.server
import json
import pathlib
import subprocess
import sys
import tempfile
import threading

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 15
CASES = {
    "en-US,en;q=0.9": ["en-US", "en"],
    "ru": ["ru"],
    "uk-UA,ru;q=0.9,en;q=0.8": ["uk-UA", "ru", "en"],
}

PAGE = b"""<!doctype html>
<script>
const read = () => ({ language: navigator.language, languages: [...navigator.languages], locale: new Intl.DateTimeFormat().resolvedOptions().locale });
const source = `const read = ${read}; postMessage(read());`;
const worker = new Worker(URL.createObjectURL(new Blob([source])));
worker.onmessage = event => fetch("/", { method: "POST", body: JSON.stringify({ page: read(), worker: event.data }) });
</script>
"""


def visit(binary, languages):
    report, answered = {}, threading.Event()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            report["header"] = self.headers["Accept-Language"]
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(PAGE)))
            self.end_headers()
            self.wfile.write(PAGE)

        def do_POST(self):
            report.update(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
            self.send_response(204)
            self.end_headers()
            answered.set()

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as data:
        process = subprocess.Popen([binary, f"http://127.0.0.1:{server.server_port}/", "--languages", languages, "--data", data],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            answered.wait(TIMEOUT)
        finally:
            process.kill()
            process.wait()
            server.shutdown()
    return report


def main():
    parser = argparse.ArgumentParser(description="Скрипты видят те же языки, что и сервер")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    options = parser.parse_args()
    failed = False
    for header, languages in CASES.items():
        seen = {"language": languages[0], "languages": languages, "locale": languages[0]}
        expected = {"header": header, "page": seen, "worker": seen}
        report = visit(options.binary, header)
        failed |= report != expected
        print("да " if report == expected else "НЕТ", header, "" if report == expected else report)
    sys.exit(failed)


if __name__ == "__main__":
    main()
