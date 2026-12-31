import argparse
import http.server
import pathlib
import subprocess
import sys
import tempfile
import threading

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 15
FRAMES = 20
PAGES = {
    "/first": f"""<!doctype html>
<script>
for (let count = 0; count < {FRAMES}; ++count)
    document.documentElement.append(Object.assign(document.createElement("iframe"), {{ srcdoc: "<script>window.kept = document.body<\\/script>" }}));
onload = () => fetch("/ready", {{ method: "POST" }});
</script>""",
    "/second": """<!doctype html>
<script>onload = () => setTimeout(() => fetch("/ready", { method: "POST" }), 500);</script>""",
    "/frames": """<!doctype html>
<script>
onload = async () => {
    const frame = document.createElement("iframe");
    document.documentElement.append(frame);
    for (let count = 0; count < 5; ++count) {
        const loaded = new Promise(resolve => frame.onload = resolve);
        frame.src = "/frame?" + count;
        await loaded;
        await new Promise(resolve => setTimeout(resolve, 50));
    }
    fetch("/ready", { method: "POST" });
};
</script>""",
    "/frame": "<!doctype html><script>window.kept = document.body</script>",
}


def collections(binary, addresses):
    ready = threading.Event()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            page = PAGES.get(self.path.split("?")[0], "").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(page)))
            self.end_headers()
            self.wfile.write(page)

        def do_POST(self):
            self.send_response(204)
            self.end_headers()
            ready.set()

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as data, tempfile.TemporaryFile() as log:
        process = subprocess.Popen([binary, "--control", "--data", data], stdin=subprocess.PIPE, stdout=log, stderr=log)
        try:
            for command in (f"load {{}}{addresses[0]}", "trace", f"load {{}}{addresses[1]}"):
                ready.clear()
                process.stdin.write((command.format(f"http://127.0.0.1:{server.server_port}") + "\n").encode())
                process.stdin.flush()
                if command != "trace" and not ready.wait(TIMEOUT):
                    return None
        finally:
            process.kill()
            process.wait()
            server.shutdown()
        log.seek(0)
        return [int(line.split(b"contexts=")[1].split()[0]) for line in log if b"event=js.heap" in line]


def main():
    parser = argparse.ArgumentParser(description="Память закрытых страниц убирается один раз и до появления следующей")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    options = parser.parse_args()
    closed = collections(options.binary, ("/first", "/second"))
    replaced = collections(options.binary, ("/second", "/frames"))
    if closed is None or replaced is None:
        sys.exit("страница не загрузилась")
    crowded = sum(count > 2 for count in replaced)
    print(f"рамок {FRAMES}, сборок мусора {len(closed)}, ожидается не больше 1")
    print(f"переходы в одной рамке, сборок {len(replaced)}, из них при уже созданной следующей странице {crowded}, ожидается 0")
    sys.exit(len(closed) > 1 or crowded > 0)


if __name__ == "__main__":
    main()
