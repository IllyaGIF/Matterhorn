import collections
import fnmatch
import json
import os
import signal
import subprocess
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

import numpy

import results
import sandbox
import slots
from browser import Browser, Crash

HERE = Path(__file__).resolve().parent
WPT = Path.home() / ".cache" / "wpt"
KINDS = {
    "testharness": "report",
    "pages": "report",
    "test262": "report",
    "reftest": "ready",
    "crashtest": "ready",
}
WIDTH, HEIGHT = 980, 600
PATIENCE, LONG_PATIENCE = 4, 15
ORIGIN = "http://web-platform.test:8000"
SECURE = "https://web-platform.test:8443"
HTTP2 = "https://web-platform.test:9000"
LOCAL = "http://localhost:8000"
PAGES = "/matterhorn/"
ANSWER = "[host] answer "
ABSENT = json.loads((HERE / "absent.json").read_text())


def enter(kind):
    hosts = results.STORE / "hosts"
    if not os.environ.get(sandbox.INSIDE):
        results.STORE.mkdir(parents=True, exist_ok=True)
        text = subprocess.run([str(WPT / "wpt"), "make-hosts-file"], cwd=WPT, capture_output=True, text=True, check=True).stdout
        hosts.write_text("127.0.0.1 localhost\n" + text)
    sandbox.enter(hosts, [
        (HERE / "report.js", WPT / "resources" / "testharnessreport.js"),
        (HERE / "testdriver.js", WPT / "resources" / "testdriver-vendor.js"),
    ])


def walk(tree, prefix=""):
    for name, value in tree.items():
        path = prefix + "/" + name
        if isinstance(value, dict):
            yield from walk(value, path)
        else:
            for item in value[1:]:
                yield "/" + (item[0] or path).lstrip("/"), item


def is_absent(address):
    folder = address.lstrip("/").split("/")[0]
    return folder in ABSENT or any("*" in pattern and fnmatch.fnmatch(address, pattern) for pattern in ABSENT)


def collect(kind, prefixes):
    if kind == "pages":
        names = sorted(str(path.relative_to(HERE / "pages")) for path in (HERE / "pages").rglob("*.html") if "resources" not in path.parts)
        return [{"test": PAGES + name, "long": True, "references": [], "fuzzy": []}
                for name in names if not prefixes or any(name.startswith(prefix) for prefix in prefixes)]
    manifest = json.loads((WPT / "MANIFEST.json").read_text())
    tests = []
    for address, item in walk(manifest["items"].get(kind, {})):
        if prefixes and not any(address.startswith("/" + prefix.lstrip("/")) for prefix in prefixes):
            continue
        if not prefixes and is_absent(address):
            continue
        extra = item[-1]
        tests.append({
            "test": address,
            "long": extra.get("timeout") == "long",
            "references": item[1] if kind == "reftest" else [],
            "fuzzy": extra.get("fuzzy", []),
        })
    return tests


def origin_of(address):
    name = address.split("?")[0]
    if name.startswith(PAGES):
        return LOCAL
    if ".h2." in name:
        return HTTP2
    if ".https." in name or ".serviceworker." in name:
        return SECURE
    return ORIGIN


class Server:
    def __init__(self, inject):
        self.directory = tempfile.mkdtemp(dir="/dev/shm")
        config = Path(self.directory) / "config.json"
        self.answers = Path(self.directory) / "answers"
        self.answers.mkdir()
        config.write_text(json.dumps({
            "ports": {"http": [8000, 8001], "https": [8443, 8444], "ws": [8888], "wss": [8889]},
            "check_subdomains": False,
            "aliases": [{"url-path": PAGES, "local-dir": str(HERE / "pages")},
                        {"url-path": "/matterhorn-answers/", "local-dir": str(self.answers)}],
            "logging": {"level": "critical", "suppress_handler_traceback": True},
        }))
        environment = {**os.environ, "WPT_ROOT": str(WPT), "WPT_CONFIG": str(config), "PYTHONDONTWRITEBYTECODE": "1"}
        if inject:
            environment["WPT_INJECT"] = str(HERE / "ready.js")
        self.log = open(results.STORE / "server.log", "w")
        self.process = subprocess.Popen([str(WPT / "_venv3" / "bin" / "python"), str(HERE / "wpt_server.py")],
                                        cwd=WPT, env=environment, stdout=self.log, stderr=self.log)
        for _ in range(200):
            try:
                urllib.request.urlopen(ORIGIN + "/resources/testharness.js", timeout=2).read()
                return
            except OSError:
                if self.process.poll() is not None:
                    break
                time.sleep(0.2)
        raise SystemExit("сервер WPT не запустился, журнал: %s" % self.log.name)

    def stop(self):
        self.process.send_signal(signal.SIGINT)
        try:
            self.process.wait(5)
        except subprocess.TimeoutExpired:
            self.process.kill()


def run_harness(browser, test, answers):
    address = origin_of(test["test"]) + test["test"]
    limit = LONG_PATIENCE if test["long"] else PATIENCE
    begin = time.monotonic()
    end = begin + limit
    subtests = {}
    status, message = "TIMEOUT", ""
    driven = False
    browser.load(address)
    try:
        for kind, page, value in browser.events(lambda: end):
            if kind == "TAP":
                browser.send("tap %f %f" % tuple(value))
            elif kind == "DRIVE":
                browser.send(value)
                driven = True
            elif kind == "LOG" and value.startswith(ANSWER):
                token, text = value[len(ANSWER):].split(" ", 1)
                part = answers / (token + ".part")
                part.write_text(text)
                part.rename(answers / token)
            if page != address:
                continue
            if kind == "RESULT":
                subtests[value[0]] = [value[1], value[2]]
            elif kind == "DONE":
                status, message = value
                break
    except Crash as crash:
        status, message = "CRASH", str(crash)
    entry = {"test": test["test"], "status": status, "message": message, "subtests": subtests, "time": round(time.monotonic() - begin, 2)}
    if status in ("CRASH", "TIMEOUT"):
        entry["log"] = browser.recent[-12:]
        browser.stop()
    elif driven:
        browser.send("restore")
    return entry


def read_image(path):
    with open(path, "rb") as source:
        data = source.read()
    header, size, _, pixels = data.split(b"\n", 3)
    width, height = map(int, size.split())
    return numpy.frombuffer(pixels, dtype=numpy.uint8).reshape(height, width, 3)


class NotReady(Exception):
    pass


def render(browser, address, limit):
    url = origin_of(address) + address
    end = time.monotonic() + limit
    browser.load(url)
    for kind, page, _ in browser.events(lambda: end):
        if kind == "READY" and page.split("#")[0] == url.split("#")[0]:
            break
    else:
        raise NotReady()
    path = os.path.join(browser.directory, "page.ppm")
    if not browser.snapshot(path):
        raise NotReady()
    image = read_image(path)
    os.unlink(path)
    return image


def difference(left, right):
    delta = numpy.abs(left.astype(numpy.int16) - right.astype(numpy.int16)).max(axis=2)
    return int(delta.max()), int(numpy.count_nonzero(delta))


def allowance(test, reference):
    chosen = [[0, 0], [0, 0]]
    for target, ranges in test["fuzzy"]:
        if target is None or reference in (target if isinstance(target, list) else [target]):
            chosen = ranges
    return chosen


def run_reftest(browser, test, cache):
    begin = time.monotonic()
    limit = LONG_PATIENCE if test["long"] else PATIENCE
    entry = {"test": test["test"], "status": "FAIL", "message": ""}
    notes = []
    try:
        image = render(browser, test["test"], limit)
        matched = None
        for reference, relation in test["references"]:
            if reference not in cache:
                cache[reference] = render(browser, reference, limit)
                while len(cache) > 48:
                    cache.popitem(last=False)
            cache.move_to_end(reference)
            depth, pixels = difference(image, cache[reference])
            depths, counts = allowance(test, reference)
            equal = depth <= depths[1] and pixels <= counts[1]
            notes.append("%s %s: %d пикселей, до %d" % (relation, reference, pixels, depth))
            if relation == "==":
                matched = bool(matched) or equal
            elif equal:
                matched = False
                break
            elif matched is None:
                matched = True
        entry["status"] = "PASS" if matched else "FAIL"
    except NotReady:
        entry["status"] = "TIMEOUT"
        entry["log"] = browser.recent[-12:]
        browser.stop()
    except Crash as crash:
        entry["status"] = "CRASH"
        entry["log"] = browser.recent[-12:]
        notes.append(str(crash))
        browser.stop()
    entry["message"] = "; ".join(notes)
    entry["time"] = round(time.monotonic() - begin, 2)
    return entry


def run_crashtest(browser, test, cache):
    begin = time.monotonic()
    entry = {"test": test["test"], "status": "PASS", "message": ""}
    try:
        render(browser, test["test"], LONG_PATIENCE)
    except NotReady:
        entry["status"] = "TIMEOUT"
        browser.stop()
    except Crash as crash:
        entry.update(status="CRASH", message=str(crash), log=browser.recent[-12:])
        browser.stop()
    entry["time"] = round(time.monotonic() - begin, 2)
    return entry


def run(kind, prefixes, binary, label, processes, resume, background, preparation=()):
    tests = collect(kind, prefixes)
    if resume:
        finished = results.read(kind, label)
        tests = [test for test in tests if test["test"] not in finished]
    tests.sort(key=lambda test: (test["references"][0][0] if test["references"] else "", test["test"]))
    writer = results.Writer(kind, label, resume)
    server = Server(KINDS[kind] == "ready")
    queue = collections.deque(tests)
    lock = threading.Lock()

    def work():
        browser = Browser(binary, WIDTH, HEIGHT, preparation=preparation)
        cache = collections.OrderedDict()
        while True:
            with lock:
                group = [queue.popleft() for _ in range(min(20, len(queue)))]
            if not group:
                break
            with slots.slot(background):
                for test in group:
                    if KINDS[kind] == "report":
                        entry = run_harness(browser, test, server.answers)
                    elif kind == "reftest":
                        entry = run_reftest(browser, test, cache)
                    else:
                        entry = run_crashtest(browser, test, cache)
                    with lock:
                        writer.add(entry, len(tests))
        browser.stop()

    threads = [threading.Thread(target=work) for _ in range(processes)]
    try:
        with slots.urgent(background):
            for thread in threads:
                thread.start()
            for thread in threads:
                thread.join()
    finally:
        server.stop()


def view(address, binary, output):
    kind = next((kind for kind in KINDS if any(test["test"] == address for test in collect(kind, [address]))), None)
    if not kind:
        raise SystemExit("нет такого теста: " + address)
    test = next(test for test in collect(kind, [address]) if test["test"] == address)
    server = Server(True)
    browser = Browser(binary, WIDTH, HEIGHT)
    try:
        images = [render(browser, target, 20) for target in [address, *(reference for reference, _ in test["references"])]]
        gap = numpy.full((HEIGHT, 6, 3), (255, 0, 255), dtype=numpy.uint8)
        joined = images[0]
        for image in images[1:]:
            joined = numpy.hstack([joined, gap, image])
        with open(output, "wb") as target:
            target.write(b"P6\n%d %d\n255\n" % (joined.shape[1], joined.shape[0]) + joined.tobytes())
        for line in browser.recent:
            print(line)
    finally:
        browser.stop()
        server.stop()
