import argparse
import http.server
import pathlib
import resource
import subprocess
import sys
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 60
SPARE = 48 << 20
SCROLL = 1200
PAGE = """<!doctype html>
<body style="margin: 0; height: 5000px">
<input id="typed" style="position: absolute; left: 0; top: 1200px; width: 300px; height: 60px">
<input id="secret" type="password" style="position: absolute; left: 0; top: 1300px; width: 300px; height: 60px">
<script>
const kept = [];
const grow = {
    objects: () => { for (;;) kept.push({ index: kept.length, list: [kept.length, 1, 2, 3] }); },
    strings: () => { for (;;) kept.push(("text" + kept.length).repeat(5000).split("t")); },
    nodes: () => { for (;;) document.body.append(document.createElement("p")); },
    big: () => {
        let errors = 0;
        for (const make of [() => new ArrayBuffer(2 ** 40), () => new ArrayBuffer(8, { maxByteLength: 2 ** 40 })]) {
            try {
                make();
            } catch (error) {
                errors += error instanceof RangeError;
            }
        }
        fetch("/big/" + errors);
    },
};
const report = () => fetch(`/report/${Math.round(scrollY)}/${typed.value}/${secret.value}`);
addEventListener("load", () => setTimeout(report, 500));
typed.oninput = report;
secret.oninput = report;
setInterval(() => fetch("/order").then(answer => answer.text()).then(name => name && grow[name]()), 200);
</script>
"""


class Site:
    def __init__(self):
        self.reports, self.order, self.big = [], "", None
        self.condition = threading.Condition()
        site = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                site.answer(self)

            def log_message(self, *arguments):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def answer(self, request):
        parts, body = request.path.split("/")[1:], ""
        with self.condition:
            if parts[0] == "report":
                self.reports.append(parts[1:])
            elif parts[0] == "big":
                self.big = parts[1]
            elif parts[0] == "order":
                body, self.order = self.order, ""
            elif parts[0] == "page":
                body = PAGE
            self.condition.notify_all()
        data = body.encode()
        request.send_response(200)
        request.send_header("Content-Type", "text/html")
        request.send_header("Content-Length", str(len(data)))
        request.end_headers()
        request.wfile.write(data)

    def wait(self, ready):
        with self.condition:
            return self.condition.wait_for(ready, TIMEOUT)


def addresses(process):
    return int(pathlib.Path(f"/proc/{process.pid}/statm").read_text().split()[0]) * resource.getpagesize()


def check(binary, growth):
    site = Site()
    with tempfile.TemporaryDirectory() as directory, open(pathlib.Path(directory) / "log", "w") as log:
        (pathlib.Path(directory) / "data").mkdir()
        process = subprocess.Popen([binary, "--control", "--data", str(pathlib.Path(directory) / "data")], stdin=subprocess.PIPE, stderr=log, text=True)

        def send(*commands):
            for command in commands:
                process.stdin.write(command + "\n")
            process.stdin.flush()

        def logged(text):
            deadline = time.monotonic() + TIMEOUT
            while time.monotonic() < deadline and process.poll() is None:
                if text in (pathlib.Path(directory) / "log").read_text(errors="replace"):
                    return True
                time.sleep(0.1)
            return False

        def finish(result):
            if result:
                print((pathlib.Path(directory) / "log").read_text(errors="replace")[-3000:], file=sys.stderr)
            if process.poll() is None:
                process.kill()
            process.wait()
            site.server.shutdown()
            return result

        send("trace", f"load http://127.0.0.1:{site.server.server_port}/page")
        if not site.wait(lambda: site.reports):
            return finish("the page did not open")
        send(f"scroll 0 {SCROLL}")
        time.sleep(1)
        send("tap 50 30")
        time.sleep(1)
        send("type words")
        if not site.wait(lambda: site.reports[-1][1:] == ["words", ""]):
            return finish("the text was not typed")
        send("tap 50 130")
        time.sleep(1)
        send("type hidden")
        if not site.wait(lambda: site.reports[-1][1:] == ["words", "hidden"]):
            return finish("the password was not typed")
        limit = addresses(process) + SPARE * (8 if growth == "big" else 1)
        resource.prlimit(process.pid, resource.RLIMIT_AS, (limit, resource.RLIM_INFINITY))
        site.order = growth
        if growth == "big":
            if not site.wait(lambda: site.big is not None):
                return finish("no answer about big buffers")
            time.sleep(2)
            released = "memory.relief" in (pathlib.Path(directory) / "log").read_text(errors="replace")
            return finish(None if site.big == "2" and not released else f"big buffers: {site.big} errors, page released: {released}")
        if not logged("page.released"):
            return finish(f"the page was not released, exit {process.poll()}")
        time.sleep(3)
        if process.poll() is not None:
            return finish(f"the browser stopped with {process.poll()}")
        resource.prlimit(process.pid, resource.RLIMIT_AS, (resource.RLIM_INFINITY, resource.RLIM_INFINITY))
        del site.reports[:]
        send("reload")
        if not site.wait(lambda: site.reports):
            return finish("the page did not open again")
        time.sleep(1)
        last = site.reports[-1]
        return finish(None if last == [str(SCROLL), "words", ""] else f"after opening again: {last}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", default=str(ROOT / "build/host/release/matterhorn"))
    parser.add_argument("growth", nargs="*", default=["objects", "strings", "nodes", "big"])
    options = parser.parse_args()
    failed = 0
    for growth in options.growth:
        problem = check(options.binary, growth)
        failed += problem is not None
        print(f"{growth}: {problem or 'passed'}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
