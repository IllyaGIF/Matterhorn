import argparse
import http.server
import pathlib
import subprocess
import sys
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
NAMES = ("first", "second", "third", "private", "hidden")
PRIVATE = ("private", "hidden")
TIMEOUT = 15
SETTLE = 2

PAGE = b"""<!doctype html>
<script>
const own = location.pathname.slice(1);
const heard = [];
addEventListener("message", event => heard.push(event.data));
const frame = document.createElement("iframe");
frame.sandbox = "allow-scripts";
frame.srcdoc = `<script>addEventListener("message", event => {
    top.postMessage("top " + event.data, "*");
    parent.postMessage("parent " + event.data, "*");
})<\\/script>`;
frame.onload = () => {
    frame.contentWindow.postMessage(own, "*");
    setTimeout(() => fetch("/heard/" + own, { method: "POST", body: heard.sort().join() }), 1000);
};
document.documentElement.append(frame);
const kept = window, child = document.createElement("iframe");
kept.secret = own;
document.documentElement.append(child);
const keptChild = child.contentWindow;
keptChild.secret = own;
const read = target => {
    try {
        return String(target.secret);
    } catch (error) {
        return error.name;
    }
};
setInterval(() => fetch("/windows/" + own, { method: "POST", body: [kept, keptChild, child.contentWindow, keptChild.parent].map(read).join() }), 300);
</script>
"""


def converse(binary):
    heard, windows, answered = {}, {}, threading.Event()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(PAGE)))
            self.end_headers()
            self.wfile.write(PAGE)

        def do_POST(self):
            _, kind, name = self.path.split("/")
            text = self.rfile.read(int(self.headers["Content-Length"])).decode()
            self.send_response(204)
            self.end_headers()
            if kind == "windows":
                windows.setdefault(name, []).append((len(heard), text))
                return
            heard[name] = text
            answered.set()

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as data:
        process = subprocess.Popen([binary, "--control", "--data", data], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for index, name in enumerate(NAMES):
                process.stdin.write(f"{'tab' if index else 'load'} http://127.0.0.1:{server.server_port}/{name}{' private' if name in PRIVATE else ''}\n".encode())
                process.stdin.flush()
                answered.wait(TIMEOUT)
                answered.clear()
            for tab in range(1, len(NAMES) + 1):
                process.stdin.write(f"select {tab}\n".encode())
                process.stdin.flush()
                time.sleep(SETTLE)
        finally:
            process.kill()
            process.wait()
            server.shutdown()
    return heard, windows


def main():
    parser = argparse.ArgumentParser(description="Сообщения и окна остаются в своей вкладке")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    options = parser.parse_args()
    heard, windows = converse(options.binary)
    failed = False
    for name in NAMES:
        expected = f"parent {name},top {name}"
        failed |= heard.get(name) != expected
        print(f"{name}: {heard.get(name, 'нет ответа') or 'ничего'}, ожидается {expected}")
        seen = windows.get(name, [])
        own = ",".join([name] * 4)
        wrong = sorted({text for _, text in seen if text != own})
        late = sum(count == len(NAMES) for count, _ in seen)
        failed |= bool(wrong) or not late
        print(f"    свои окна: ответов {len(seen)}, после открытия всех вкладок {late}, чужое {wrong or 'нет'}")
    sys.exit(failed)


if __name__ == "__main__":
    main()
