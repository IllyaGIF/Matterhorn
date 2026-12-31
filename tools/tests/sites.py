import base64
import json
import os
import re
import statistics
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

import results
import sandbox
import slots
from browser import Browser, Crash
from chrome import Chrome, Tab

HERE = Path(__file__).resolve().parent
WIDTH, HEIGHT, RATIO = 375, 667, 2
AGENT = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
STORE = results.STORE / "sites"
RECORDS = STORE / "records"
SMALL = 2
PART = "MATTERHORN_SITES_PART"


def addresses(filters):
    lines = [line.strip() for line in (HERE / "sites.txt").read_text().splitlines() if line.strip()]
    return [line for line in lines if not filters or any(text in line for text in filters)]


def name_of(address):
    return re.sub(r"[^a-z0-9.]+", "-", address.split("://")[1].lower()).strip("-")[:80]


def record_page(tab, address, limit=30, settle=6):
    responses = {}
    tab.call("Fetch.enable", {"patterns": [{"urlPattern": "*", "requestStage": "Response"}]})
    tab.navigate(address)
    start = time.monotonic()
    finish = start + limit
    steps = []
    for event in tab.events(lambda: finish):
        if steps and time.monotonic() >= steps[0]:
            steps.pop(0)
            tab.send("Runtime.evaluate", {"expression": "scrollBy(0, innerHeight)"})
        if not event:
            continue
        method = event["method"]
        if method == "Page.loadEventFired" and finish == start + limit:
            loaded = time.monotonic()
            finish = min(finish, loaded + settle)
            steps = [loaded + 1.5 + 0.4 * index for index in range(6)]
        if method != "Fetch.requestPaused":
            continue
        details = event["params"]
        url = details["request"]["url"].split("#")[0]
        status = details.get("responseStatusCode")
        body = ""
        if status and status not in (204, 301, 302, 303, 304, 307, 308):
            try:
                result = tab.call("Fetch.getResponseBody", {"requestId": details["requestId"]})
                body = result["body"] if result["base64Encoded"] else base64.b64encode(result["body"].encode()).decode()
            except (RuntimeError, TimeoutError):
                status = None
        if status and url.startswith("http") and (url not in responses or responses[url]["status"] >= 400):
            responses[url] = {"status": status, "body": body, "headers": [[header["name"], header["value"]] for header in details.get("responseHeaders", [])]}
        tab.send("Fetch.continueRequest", {"requestId": details["requestId"]})
    return responses


def record(filters, again):
    from archive import Archive

    RECORDS.mkdir(parents=True, exist_ok=True)
    wanted = [address for address in addresses(filters) if again or not (RECORDS / (name_of(address) + ".json.gz")).exists()]

    def work(address):
        chrome = Chrome(["--lang=en-US", "--disable-features=IsolateOrigins,site-per-process"])
        try:
            tab = Tab(chrome, WIDTH, HEIGHT, RATIO, AGENT)
            responses = record_page(tab, address)
            if any(response["status"] == 200 and response["body"] for response in responses.values()):
                Archive.save(RECORDS / (name_of(address) + ".json.gz"), address, responses)
                return address, len(responses), sum(len(response["body"]) for response in responses.values()) * 3 // 4
            return address, 0, 0
        except Exception as error:
            return address, -1, str(error)
        finally:
            chrome.stop()

    with ThreadPoolExecutor(2) as pool:
        for address, count, size in pool.map(work, wanted):
            print("%s: %s" % (address, "%d ответов, %.1f МБ" % (count, size / 1e6) if count > 0 else "не записан %s" % (size or "")), flush=True)


def share(count):
    if count < 2 or os.environ.get(sandbox.INSIDE) or os.environ.get(PART):
        return False
    hosts()
    workers = [subprocess.Popen([sys.executable, *sys.argv], env={**os.environ, PART: "%d/%d" % (index, count)}) for index in range(count)]
    for worker in workers:
        worker.wait()
    return True


def mine(lines):
    index, count = map(int, os.environ.get(PART, "0/1").split("/"))
    return lines[index::count]


def hosts():
    from archive import Archive

    path = STORE / "hosts"
    names = {"localhost"}
    for record in RECORDS.glob("*.json.gz"):
        index = record.with_suffix("").with_suffix(".hosts")
        if not index.exists() or index.stat().st_mtime < record.stat().st_mtime:
            index.write_text("\n".join(sorted(name for name in Archive(record).hosts() if name)))
        names.update(index.read_text().split())
    path.write_text("".join("127.0.0.1 %s\n" % name for name in sorted(names)))


def enter():
    if not os.environ.get(sandbox.INSIDE) and not os.environ.get(PART):
        hosts()
    sandbox.enter(STORE / "hosts")


class Collector:
    def __init__(self):
        self.parts = {}
        self.total = 0

    def add(self, value):
        index, self.total, text = value
        self.parts[index] = text

    def result(self):
        if not self.total or len(self.parts) < self.total:
            return None
        return json.loads("".join(self.parts[index] for index in range(self.total)))


def visit_chrome(chrome, address, picture, limit=20):
    tab = Tab(chrome, WIDTH, HEIGHT, RATIO, AGENT)
    collector = Collector()
    end = time.monotonic() + limit
    try:
        tab.navigate(address)
        for event in tab.events(lambda: end):
            if not event or event["method"] != "Runtime.consoleAPICalled":
                continue
            text = event["params"]["args"][0].get("value") if event["params"]["args"] else None
            if isinstance(text, str) and text.startswith("MH-SITE "):
                collector.add(json.loads(text[8:])[1])
                if collector.result():
                    tab.snapshot(picture)
                    return collector.result()
        return None
    finally:
        tab.close()


def visit_engine(binary, address, picture, limit=30):
    browser = Browser(binary, WIDTH, HEIGHT, RATIO)
    collector = Collector()
    start = time.monotonic()
    end = start + limit
    try:
        browser.load(address)
        for kind, _, value in browser.events(lambda: end):
            if kind != "SITE":
                continue
            collector.add(value)
            answer = collector.result()
            if answer:
                answer["time"] = round(time.monotonic() - start, 1)
                raw = str(picture) + ".ppm"
                if browser.snapshot(raw):
                    Image.open(raw).save(picture)
                    os.unlink(raw)
                return answer
        return {"failure": "нет ответа", "log": browser.recent[-10:]}
    except Crash as crash:
        return {"failure": "падение: %s" % crash, "log": browser.recent[-10:]}
    finally:
        browser.stop()


def keyed(items):
    counts = {}
    table = {}
    for item in items:
        counts[item[0]] = counts.get(item[0], 0) + 1
        table["%s #%d" % (item[0], counts[item[0]])] = item
    return table


def difference(expected, actual):
    first, second = keyed(expected["items"]), keyed(actual["items"])
    common = [key for key in first if key in second]
    good = 0
    changes = []
    shift = 0
    for key in common:
        a, b = first[key], second[key]
        moved = b[2] - a[2]
        jump = moved - shift
        deltas = [b[1] - a[1], jump, b[3] - a[3], b[4] - a[4]]
        styles = [[x, y] for x, y in zip(a[5], b[5]) if x != y] if len(a) > 5 and len(b) > 5 else []
        if all(abs(delta) <= SMALL for delta in deltas):
            good += 1
        if any(abs(delta) > SMALL for delta in deltas) or styles:
            changes.append([key, a[1:5], b[1:5], round(jump, 1), styles])
        shift = moved
    return {
        "score": round(100 * good / max(1, len(first))),
        "expected": len(first),
        "common": len(common),
        "absent": [key for key in first if key not in second][:60],
        "extra": [key for key in second if key not in first][:60],
        "changes": changes[:200],
        "size": [expected["size"], actual["size"]],
        "errors": [error for error in actual["errors"] if error not in expected["errors"]],
        "chromeErrors": expected["errors"],
        "states": [expected["state"], actual["state"], actual.get("time")],
    }


def join(first, second, output):
    images = [Image.open(path).convert("RGB") for path in (first, second) if path.exists()]
    if not images:
        return
    joined = Image.new("RGB", (sum(image.width for image in images) + 12 * (len(images) - 1), max(image.height for image in images)), (255, 0, 255))
    left = 0
    for image in images:
        joined.paste(image, (left, 0))
        left += image.width + 12
    joined.save(output)


def check(filters, binary, label, fresh):
    from archive import Archive, Replay

    folder = STORE / label
    shared = STORE / "chrome"
    folder.mkdir(parents=True, exist_ok=True)
    shared.mkdir(exist_ok=True)
    replay = Replay()
    chrome = None
    try:
        with slots.urgent(False):
            for address in mine(addresses(filters)):
                name = name_of(address)
                path = RECORDS / (name + ".json.gz")
                if not path.exists():
                    continue
                archive = Archive(path)
                replay.open(archive)
                reference = shared / (name + ".json")
                with slots.slot(False):
                    if fresh or not reference.exists() or reference.stat().st_mtime < path.stat().st_mtime:
                        if not chrome:
                            chrome = Chrome(["--lang=en-US", "--no-sandbox", "--ignore-certificate-errors"])
                        expected = visit_chrome(chrome, address, shared / (name + ".png"))
                        if not expected:
                            print("%s: Chrome не ответил" % name, flush=True)
                            continue
                        reference.write_text(json.dumps(expected, ensure_ascii=False))
                    replay.missing = []
                    actual = visit_engine(binary, address, folder / (name + ".png"))
                expected = json.loads(reference.read_text())
                (folder / (name + ".raw.json")).write_text(json.dumps(actual, ensure_ascii=False))
                summary = {"score": 0, "failure": actual["failure"], "log": actual["log"]} if "failure" in actual else difference(expected, actual)
                summary["missing"] = [url[:160] for url in replay.missing[:20]]
                (folder / (name + ".json")).write_text(json.dumps(summary, ensure_ascii=False, indent=1))
                join(shared / (name + ".png"), folder / (name + ".png"), folder / (name + ".pair.png"))
                print("%3d%% %s %s" % (summary["score"], name, summary.get("failure") or "ошибок %d, высота %s -> %s" % (
                    len(summary["errors"]), summary["size"][0][1], summary["size"][1][1])), flush=True)
    finally:
        if chrome:
            chrome.stop()


def report(label):
    summaries = [json.loads(path.read_text()) for path in (STORE / label).glob("*.json") if not path.name.endswith(".raw.json")]
    if not summaries:
        print("нет результатов")
        return
    scores = [summary["score"] for summary in summaries]
    print("сайтов %d, среднее совпадение %.1f%%, медиана %d%%, без ответа %d, с ошибками скриптов %d" % (
        len(scores), statistics.mean(scores), statistics.median(scores), sum("failure" in summary for summary in summaries),
        sum(bool(summary.get("errors")) for summary in summaries)))
