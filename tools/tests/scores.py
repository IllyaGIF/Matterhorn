import functools
import http.server
import json
import subprocess
import threading
import time
from pathlib import Path

import results
import slots
from browser import Browser

HERE = Path(__file__).resolve().parent
SOURCES = {
    "html5test": "https://github.com/NielsLeenheer/html5test.git",
    "css3test": "https://github.com/LeaVerou/css3test.git",
}
ACID = Path.home() / ".cache" / "wpt" / "acid"
PAGES = ("html5test", "css3test", "acid3")


class Handler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        parts = path.split("?")[0].lstrip("/").split("/")
        if ".." in parts:
            return str(HERE / "absent")
        if parts[0] in SOURCES:
            return str(results.STORE.joinpath(*parts))
        if parts[0] == "acid":
            return str(ACID.joinpath(*parts[1:]))
        if parts[0] == "assets":
            return str(results.STORE.joinpath("html5test", *parts))
        return str(HERE / parts[-1])

    def log_message(self, *arguments):
        pass


def fetch_sources():
    results.STORE.mkdir(parents=True, exist_ok=True)
    for name, address in SOURCES.items():
        if not (results.STORE / name).exists():
            subprocess.run(["git", "clone", "-q", "--depth", "1", address, str(results.STORE / name)], check=True)


def measure(binary, address, limit=40):
    browser = Browser(binary, 980, 600)
    end = time.monotonic() + limit
    try:
        with slots.slot(False):
            browser.load(address)
            for kind, _, value in browser.events(lambda: end):
                if kind == "SCORE":
                    return value
        return {"error": "нет ответа", "log": browser.recent}
    finally:
        browser.stop()


def run(binary, label):
    fetch_sources()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    scores = {}
    with slots.urgent(False):
        for name in PAGES:
            scores[name] = measure(binary, "http://127.0.0.1:%d/%s.html" % (server.server_port, name))
            print("%s: %s из %s %s" % (name, scores[name].get("score"), scores[name].get("maximum"), scores[name].get("error", "")), flush=True)
    server.shutdown()
    folder = results.STORE / "scores"
    folder.mkdir(exist_ok=True)
    (folder / (label + ".json")).write_text(json.dumps(scores, ensure_ascii=False, indent=1))
