import argparse
import http.server
import pathlib
import re
import subprocess
import sys
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELD = 4
SHARE = 0.4
PAGE = """<!doctype html>
<body>
<p>%s</p>
<div id="heavy"></div>
<script>
heavy.innerHTML = "<p>word <b>word</b> <i>word</i></p>".repeat(6000);
let turn = 0;
setInterval(() => heavy.style.fontSize = 12 + ++turn %% 7 + "px", 20);
</script>
<script src="/held.js"></script>
<p>end</p>
""" % ("word " * 80)


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        held = self.path == "/held.js"
        if held:
            time.sleep(HELD)
        body = b"" if held else PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/javascript" if held else "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *arguments):
        pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", type=pathlib.Path, default=ROOT / "build/host/release/matterhorn-tests")
    binary = parser.parse_args().binary.resolve()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    command = [str(binary), f"http://127.0.0.1:{server.server_port}/", "--timeout", str(HELD + 4)]
    output = subprocess.run(command, capture_output=True, text=True, errors="replace").stderr
    events = [(float(at), name, detail) for at, name, detail in re.findall(r"t_ms=([\d.]+) nav=\d+ event=(\S+) (.*)", output)]
    shown = next((at for at, name, _ in events if name == "page.document"), None)
    ready = next((at for at, name, _ in events if name == "dom.ready"), None)
    if shown is None or ready is None or ready - shown < HELD * 500:
        sys.exit(f"the page was not shown while it was arriving: shown {shown}, parsed {ready}")
    spent = [float(re.search(r"duration_ms=([\d.]+)", detail)[1]) for at, name, detail in events
             if name == "cpu.end" and re.search("stage=(layout.total|layout.restyle|paint.list) ", detail) and shown < at < ready]
    share = sum(spent) / (ready - shown)
    print(f"{len(spent)} renderings took {sum(spent):.0f} ms of {ready - shown:.0f} ms while the page was arriving")
    if len(spent) < 2 or share > SHARE:
        sys.exit(f"renderings must repeat and take at most {SHARE:.0%} of the time, took {share:.0%}")


main()
