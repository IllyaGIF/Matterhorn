import argparse
import functools
import http.server
import pathlib
import re
import subprocess
import sys
import tempfile
import threading

ROOT = pathlib.Path(__file__).resolve().parents[2]
PAGES = ROOT / "tools/tests/code/support"
KINDS = ("markup", "scripted", "parsed", "varied")
SETTLED_PASS = 3
ALLOWED_GROWTH = 1.25
ALLOWED_SLACK = 16
TIMEOUT = 60


def resident(process):
    status = pathlib.Path(f"/proc/{process.pid}/status").read_text()
    return int(re.search(r"VmRSS:\s+(\d+)", status)[1]) / 1024


def measure(binary, kind, passes):
    sizes, finished = [], threading.Event()

    class Handler(http.server.SimpleHTTPRequestHandler):
        def do_POST(self):
            sizes.append(resident(process))
            self.send_response(204)
            self.end_headers()
            if len(sizes) == passes:
                finished.set()

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=PAGES))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as data:
        process = subprocess.Popen([binary, "--control", "--data", data], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            address = f"http://127.0.0.1:{server.server_port}/rebuilt_list.html?kind={kind}&passes={passes}"
            process.stdin.write(f"load {address}\n".encode())
            process.stdin.flush()
            finished.wait(TIMEOUT)
        finally:
            process.kill()
            process.wait()
            server.shutdown()
    return sizes


def main():
    parser = argparse.ArgumentParser(description="Память страницы, которая много раз заменяет список")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    parser.add_argument("--passes", type=int, default=20)
    options = parser.parse_args()
    failed = False
    for kind in KINDS:
        sizes = measure(options.binary, kind, options.passes)
        complete = len(sizes) == options.passes
        limit = sizes[SETTLED_PASS - 1] * ALLOWED_GROWTH + ALLOWED_SLACK if complete else 0
        passed = complete and sizes[-1] <= limit
        failed |= not passed
        print(f"{kind}: {'да' if passed else 'нет'}, проходов {len(sizes)}, МиБ после третьего {sizes[SETTLED_PASS - 1]:.0f}, "
            f"после последнего {sizes[-1]:.0f}, предел {limit:.0f}" if sizes else f"{kind}: нет, страница не ответила")
    return failed


if __name__ == "__main__":
    sys.exit(main())
