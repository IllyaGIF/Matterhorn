import argparse
import http.server
import pathlib
import queue
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 20
SETTLE = 1.5
PICTURE_SIZE = (300, 60)
SENTENCE = "The ridge was climbed early in the morning, and the party reached the top before the weather turned. "
PARAGRAPH = f"<p>{SENTENCE * 3}</p>"
HEAD = "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><title>The ridge | Journal</title>"
ALIVE = """<script>
const token = Math.random();
document.cookie = "secret=1";
fetch("/seen/start/" + token);
document.addEventListener("visibilitychange", () => fetch("/seen/" + document.visibilityState + "/" + token));
</script>"""
CARD = f"<article><h2><a href=/other>Another story</a></h2><p>{SENTENCE * 2}</p></article>"
HOSTILE = """
<p onclick="fetch('/bad/attribute')" style="background:url(/bad/style)">TEXT</p>
<script>fetch("/start")</script><script src=/start></script>
<img src=/good.png width=300 height=60 onerror="fetch('/bad/handler')" onload="fetch('/bad/load')">
<p>TEXT<a href="javascript:fetch('/bad/address')">TEXT</a></p>
<p>TEXT<a href=" jav&#9;ascript:fetch('/bad/hidden-address')">TEXT</a></p>
<p>TEXT<a href="data:text/html,<script src=http://HOST/bad/data></script>">TEXT</a></p>
<p>&lt;script src=http://HOST/bad/text&gt;&lt;/script&gt;&lt;img src=http://HOST/bad/text-picture&gt; TEXT</p>
<img width=300 height=60 src=/good-two.png alt='"><script src="http://HOST/bad/description"></script><img src="http://HOST/bad/description-picture'>
<iframe src=/start></iframe><iframe srcdoc="<script src=http://HOST/start></script>"></iframe>
<object data=/start></object><embed src=/start>
<form action=/bad/form><input name=a><button>TEXT</button></form>
<svg width=300 height=60><script href=/start></script><image href=/start width=10 height=10 /><a href="javascript:fetch('/bad/drawing')"><text y=20>TEXT</text></a></svg>
<math><annotation-xml encoding="text/html"><img src=/start></annotation-xml></math>
<noscript><img src=http://HOST/bad/noscript></noscript>
<template><img src=http://HOST/bad/template></template>
<meta http-equiv=refresh content="600;url=/bad/refresh"><link rel=stylesheet href=/start><style>p{color:red}</style>
<a name="x" id='x"><script src="http://HOST/bad/name"></script>'></a>
<p><a href='#x"><script src="http://HOST/bad/name"></script>'>TEXT</a></p>
<pre>TEXT</pre>
"""
PAGES = {
    "article": HEAD + ALIVE + "<h1>The ridge</h1><p class=byline>By Ann Lee</p><time datetime=2026-12-30></time>" + PARAGRAPH * 12,
    "links": HEAD + "<h1>The ridge</h1><p><a href=/other>" + SENTENCE + "</a></p>" + PARAGRAPH * 6,
    "fragment": HEAD + "<h1>The ridge</h1><p><a href=#end>" + SENTENCE + "</a></p>" + PARAGRAPH * 20 + "<p id=end>End</p>",
    "hostile": HEAD + "<h1>The ridge</h1>" + PARAGRAPH * 2 + HOSTILE.replace("TEXT", SENTENCE) + PARAGRAPH * 2,
    "deep": HEAD + "<h1>The ridge</h1>" + PARAGRAPH * 4 + "<div><i>" * 3000 + SENTENCE,
    "other": HEAD + "<p>Other",
    "list": HEAD + "<h1>Journal</h1>" + CARD * 12,
    "short": HEAD + "<h1>The ridge</h1><p>" + SENTENCE,
    "menu": HEAD + "<h1>Journal</h1><ul>" + f"<li><a href=/other>{SENTENCE}</a>" * 30,
    "product": HEAD.replace("<title>", "<meta property=og:type content=product><title>") + "<h1>Boots</h1>" + PARAGRAPH * 6,
    "uk/": HEAD + "<h1>Shop</h1>" + PARAGRAPH * 6,
    "search?q=the+ridge": HEAD + "<form><input name=q value='the ridge'></form>" + PARAGRAPH * 6,
    "far": HEAD + "<h1>Shop</h1>" + "<a href=/other><img width=300 height=300></a>" * 20 + PARAGRAPH * 6,
}
ARTICLES = ("article", "links", "fragment", "hostile", "deep")


def draw(width, height):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress((b"\0" + b"\x80" * width) * height)) + chunk(b"IEND", b""))


PICTURE = draw(*PICTURE_SIZE)


class Browser:
    def __init__(self, binary, directory):
        self.lines = queue.Queue()
        self.output = []
        self.process = subprocess.Popen([binary, "--control", "--data", directory, "--width", "375", "--height", "600"],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors="replace")
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.process.stderr:
            self.output.append(line)
            self.lines.put(line.strip())

    def ask(self, command, answer, timeout=TIMEOUT):
        while not self.lines.empty():
            self.lines.get()
        self.send(command)
        limit = time.monotonic() + timeout
        while time.monotonic() < limit:
            try:
                line = self.lines.get(timeout=0.1)
            except queue.Empty:
                continue
            if line.startswith("[host] " + answer):
                return line[7 + len(answer):].strip()
        return None

    def send(self, command):
        self.process.stdin.write(command + "\n")
        self.process.stdin.flush()

    def close(self):
        self.send("quit")
        self.process.stdin.close()
        try:
            return self.process.wait(TIMEOUT)
        except subprocess.TimeoutExpired:
            self.process.kill()
            return self.process.wait()


def serve(requests):
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            requests.append(self.path)
            page = PAGES.get(self.path[1:].split("#")[0])
            picture = self.path.endswith(".png")
            body = PICTURE if picture else page.replace("HOST", self.headers["Host"]).encode() if page else b""
            self.send_response(200 if body else 404)
            self.send_header("Content-Type", "image/png" if picture else "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *arguments):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def check(browser, address, requests):
    results = []

    def note(name, passed, detail=""):
        results.append(passed)
        print(f"{'верно ' if passed else 'ОШИБКА'} {name} {detail if not passed else ''}")

    def load(name):
        browser.ask(f"load {address}/{name}", "loaded")
        time.sleep(SETTLE)
        requests.clear()

    for name in PAGES:
        load(name)
        found = browser.ask("article", "article")
        note(f"статья на странице {name}: {'да' if name in ARTICLES else 'нет'}", found == ("found" if name in ARTICLES else "missing"), found)
        if name in ARTICLES:
            opened = browser.ask("reader dark 1", "reader shown") == "at 0" and browser.ask("reader close", "reader hidden") == "at 0"
            note(f"страница {name} открывается для чтения и закрывается", opened)
        else:
            note(f"страница {name} не открывается для чтения", browser.ask("reader light 0", "reader shown", SETTLE) is None)

    load("article")
    browser.send("scroll 0 700")
    time.sleep(SETTLE)
    note("чтение открывается сверху", browser.ask("reader light 0", "reader shown") == "at 0")
    for style in ("dark 0", "dark 2", "light -2", "light 0"):
        browser.send("reader " + style)
    time.sleep(SETTLE)
    note("выход на то же место", browser.ask("reader close", "reader hidden") == "at 700")
    time.sleep(SETTLE)
    seen = [path.split("/")[2:] for path in requests if path.startswith("/seen/")]
    note("страница не загружалась заново", "/article" not in requests and [state for state, _ in seen] == ["hidden", "visible"] and len({token for _, token in seen}) == 1, requests)

    load("links")
    browser.ask("reader light 0", "reader shown")
    browser.ask("tap 60 120", "loaded")
    note("ссылка открывается", "/other" in requests, requests)
    browser.ask("back", "loaded")
    note("возврат к статье", browser.ask("article", "article") == "found")

    load("fragment")
    browser.ask("reader light 0", "reader shown")
    browser.send("tap 60 120")
    time.sleep(SETTLE)
    note("ссылка внутри статьи остаётся в чтении", not requests and browser.ask("reader close", "reader hidden") == "at 0", requests)

    load("hostile")
    browser.ask("reader light 0", "reader shown")
    time.sleep(SETTLE)
    for top in range(0, 6000, 500):
        browser.send(f"scroll 0 {top}")
        time.sleep(0.15)
        for y in range(10, 600, 24):
            browser.send(f"tap 60 {y}")
            browser.send(f"tap 200 {y}")
    time.sleep(SETTLE * 2)
    note("опасная разметка ничего не запросила", all(path.startswith("/good") for path in requests), requests)
    note("чтение не ушло со страницы", (browser.ask("reader close", "reader hidden") or "").startswith("at"))
    return results


def main():
    parser = argparse.ArgumentParser(description="Режим чтения: где он есть, выход, ссылки и опасная разметка")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    options = parser.parse_args()
    requests = []
    server = serve(requests)
    with tempfile.TemporaryDirectory() as directory:
        browser = Browser(str(options.binary), directory)
        try:
            results = check(browser, f"http://127.0.0.1:{server.server_port}", requests)
        finally:
            code = browser.close()
        server.shutdown()
    print(f"верно {sum(results)} из {len(results)}, код выхода {code}")
    if code:
        print("".join(browser.output[-60:]))
    sys.exit(not all(results) or code != 0)


if __name__ == "__main__":
    main()
