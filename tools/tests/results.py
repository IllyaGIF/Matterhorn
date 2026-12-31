import collections
import json
import time
from pathlib import Path

STORE = Path.home() / ".cache" / "matterhorn-tests"
PASSING = {"PASS", "OK"}


def path_of(suite, label):
    return STORE / suite / (label + ".jsonl")


def read(suite, label):
    entries = {}
    path = path_of(suite, label)
    if path.exists():
        with open(path) as lines:
            for line in lines:
                entry = json.loads(line)
                entries[entry["test"]] = entry
    return entries


class Writer:
    def __init__(self, suite, label, keep):
        path = path_of(suite, label)
        path.parent.mkdir(parents=True, exist_ok=True)
        self.file = open(path, "a" if keep else "w", buffering=1)
        self.begin = time.monotonic()
        self.count = 0

    def add(self, entry, total):
        self.file.write(json.dumps(entry, ensure_ascii=True) + "\n")
        self.count += 1
        if self.count % 200 == 0 or self.count == total:
            print("%d/%d %.0f s" % (self.count, total, time.monotonic() - self.begin), flush=True)


def tally(entry):
    subtests = entry.get("subtests")
    if subtests:
        return sum(status == "PASS" for status, _ in subtests.values()), len(subtests)
    return int(entry["status"] in PASSING), 1


def area(test, depth):
    parts = test.lstrip("/").split("/")
    return "/".join(parts[:min(depth, max(len(parts) - 1, 1))])


def summarize(entries, depth=1):
    rows = collections.defaultdict(lambda: [0, 0, 0, 0, 0, 0])
    for test, entry in entries.items():
        passed, total = tally(entry)
        for key in (area(test, depth), "ВСЕГО"):
            row = rows[key]
            row[0] += passed
            row[1] += total
            row[2] += int(passed == total and entry["status"] in PASSING)
            row[3] += 1
            row[4] += int(entry["status"] == "CRASH")
            row[5] += int(entry["status"] == "TIMEOUT")
    return rows


def show(entries, depth):
    rows = summarize(entries, depth)
    print("| Раздел | Проверок прошло | Всего | % | Файлов целиком | Файлов | Падений | Не успели |")
    print("|---|---|---|---|---|---|---|---|")
    for name in sorted(rows, key=lambda key: (key != "ВСЕГО", key)):
        passed, total, whole, files, crashes, timeouts = rows[name]
        print("| %s | %d | %d | %.1f | %d | %d | %d | %d |" % (name, passed, total, 100 * passed / total, whole, files, crashes, timeouts))


def outcomes(entry):
    subtests = entry.get("subtests") or {}
    result = {name: status for name, (status, _) in subtests.items()}
    result[""] = entry["status"]
    return result


def compare(before, after):
    worse = []
    better = 0
    for test in sorted(before.keys() & after.keys()):
        old = outcomes(before[test])
        new = outcomes(after[test])
        for name in old:
            was = old[name] in PASSING
            now = new.get(name) in PASSING
            better += now and not was
            if was and not now:
                worse.append((test, name, old[name], new.get(name, "MISSING")))
        better += sum(status in PASSING for name, status in new.items() if name not in old)
    return worse, better
