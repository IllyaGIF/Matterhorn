import hashlib
import http.server
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor

INFORMATION = b"<plist><dict><key>CFBundleShortVersionString</key><string>0.2.0</string></dict></plist>" * 20
CHECKED, DOWNLOADING, VERIFYING, DOWNLOADED, FAILED = 2, 3, 4, 5, 6
NETWORK, BUSY, MISSING, STORAGE, DAMAGED = 1, 4, 5, 6, 7


def package(entries, method=zipfile.ZIP_DEFLATED):
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", method) as archive:
        for name, contents in entries:
            archive.writestr(name, contents)
    return output.getvalue()


NOISE = b"".join(hashlib.sha256(str(index).encode()).digest() for index in range(100_000))
PLIST = ("Payload/Matterhorn.app/Info.plist", INFORMATION)
PACKAGE = package([("Payload/Matterhorn.app/en.lproj/Info.plist", b"no"), ("Payload/Matterhorn.app/Matterhorn", NOISE), PLIST])
STORED = package([("Payload/Matterhorn.app/Matterhorn", NOISE), PLIST], zipfile.ZIP_STORED)
SPOILED = bytearray(PACKAGE)
SPOILED[len(PACKAGE) // 2:len(PACKAGE) // 2 + 64] = bytes(64)
SPOILED = bytes(SPOILED)
SPOILED_STORED = STORED.replace(NOISE[1_000_000:1_000_064], bytes(64), 1)
NO_PLIST = package([("Payload/Matterhorn.app/Matterhorn", NOISE)])


class Case:
    def __init__(self, name, expected, contents=PACKAGE, feed=None, status=200, reply=None, partial=b"", minimum_requests=1, target=None, cancel=False, failure=0):
        self.name, self.expected, self.failure, self.contents, self.feed, self.status = name, expected, failure, contents, feed, status
        self.reply, self.partial, self.minimum_requests, self.target, self.cancel = reply, partial, minimum_requests, target, cancel
        self.requests = []


def release(base, contents=PACKAGE, **changes):
    asset = {"name": "Matterhorn-0.2.0.ipa", "state": "uploaded", "size": len(contents), "digest": "sha256:" + hashlib.sha256(contents).hexdigest(), "browser_download_url": base + "/packages/Matterhorn.ipa", "uploader": {"login": "a", "n": [1, -2.5e3, None, True]}}
    asset.update(changes.pop("asset", {}))
    feed = {"url": "x", "tag_name": "v0.2.0", "draft": False, "prerelease": False, "body": "Новое \"в кавычках\" \\ \u0001 😀", "assets": [{"name": "notes.txt", "state": "uploaded", "size": 1, "digest": None, "browser_download_url": base + "/packages/notes.txt"}, asset]}
    feed.update(changes)
    return json.dumps(feed, ensure_ascii=changes.get("ascii", True)).encode()


def whole(site, case, start, count):
    site.answer(200, case.contents)


def ranged(site, case, start, count):
    site.answer(206 if start else 200, case.contents[start:], start)


def dropping(site, case, start, count):
    site.answer(206 if start else 200, case.contents[start:], start, limit=700_000)


def dead(site, case, start, count):
    site.close_connection = True


def refusing_first(site, case, start, count):
    if count <= 2:
        return dead(site, case, start, count)
    ranged(site, case, start, count)


def overloaded_first(site, case, start, count):
    site.answer(503, b"") if count <= 2 else ranged(site, case, start, count)


def damaged_first(site, case, start, count):
    body = case.contents[start:]
    site.answer(206 if start else 200, b"\0" * len(body) if count == 1 else body, start)


def always_damaged(site, case, start, count):
    site.answer(200, b"\0" * len(case.contents))


def longer(site, case, start, count):
    site.answer(200, case.contents + b"more")


def wrong_range(site, case, start, count):
    site.answer(206, case.contents, 0) if start else site.answer(200, case.contents)


def unsatisfiable(site, case, start, count):
    site.answer(416, b"") if start else site.answer(200, case.contents)


def redirecting(site, case, start, count):
    if "signed" not in site.path:
        site.send_response(302)
        site.send_header("Location", site.path + "?signed=1&start=" + str(start))
        site.send_header("Content-Length", "0")
        site.end_headers()
        return
    dropping(site, case, start, count)


def gone(site, case, start, count):
    site.answer(404, b"")


def slow(site, case, start, count):
    site.answer(200, case.contents, pause=0.05)


CASES = [
    Case("обычная загрузка", DOWNLOADED, reply=whole),
    Case("пакет без сжатия", DOWNLOADED, contents=STORED, reply=whole),
    Case("обрывы, докачка по частям", DOWNLOADED, reply=dropping, minimum_requests=4),
    Case("перенаправление и обрывы", DOWNLOADED, reply=redirecting, minimum_requests=8),
    Case("сервер дважды не ответил", DOWNLOADED, reply=refusing_first, minimum_requests=3),
    Case("сервер дважды перегружен", DOWNLOADED, reply=overloaded_first, minimum_requests=3),
    Case("продолжение после перезапуска", DOWNLOADED, reply=ranged, partial=PACKAGE[:1_000_000]),
    Case("файл уже скачан", DOWNLOADED, reply=gone, partial=PACKAGE, minimum_requests=0),
    Case("чужое начало файла", DOWNLOADED, reply=ranged, partial=b"x" * 1_000_000, minimum_requests=2),
    Case("файл длиннее нужного", DOWNLOADED, reply=ranged, partial=PACKAGE + b"tail"),
    Case("сервер не умеет докачку", DOWNLOADED, reply=whole, partial=PACKAGE[:1_000_000]),
    Case("сервер ошибся с диапазоном", DOWNLOADED, reply=wrong_range, partial=PACKAGE[:1_000_000], minimum_requests=2),
    Case("диапазон отклонён", DOWNLOADED, reply=unsatisfiable, partial=PACKAGE[:1_000_000], minimum_requests=2),
    Case("один раз пришёл битый файл", DOWNLOADED, reply=damaged_first, minimum_requests=2),
    Case("файл всегда битый", FAILED, reply=always_damaged, failure=DAMAGED, minimum_requests=2),
    Case("файл длиннее обещанного", FAILED, reply=longer, failure=DAMAGED),
    Case("в пакете нет описания", FAILED, contents=NO_PLIST, reply=whole, failure=DAMAGED),
    Case("пакет испорчен до выпуска", FAILED, contents=SPOILED, reply=whole, failure=DAMAGED),
    Case("несжатый пакет испорчен до выпуска", FAILED, contents=SPOILED_STORED, reply=whole, failure=DAMAGED),
    Case("пакет обрезан до выпуска", FAILED, contents=PACKAGE[:-500_000], reply=whole, failure=DAMAGED),
    Case("файл удалён с сервера", FAILED, reply=gone, failure=MISSING),
    Case("сервер пропал", FAILED, reply=dead, failure=NETWORK, minimum_requests=6),
    Case("некуда писать", FAILED, reply=whole, target="/dev/full", failure=STORAGE),
    Case("папки нет", FAILED, reply=whole, target="/nonexistent/update.ipa", failure=STORAGE, minimum_requests=0),
    Case("отмена", None, reply=slow, cancel=True),
    Case("номер без v", CHECKED, feed=lambda base: release(base, tag_name="0.2.0")),
    Case("кириллица без экранирования", CHECKED, feed=lambda base: release(base, ascii=False)),
    Case("черновик", FAILED, feed=lambda base: release(base, draft=True), failure=MISSING),
    Case("предварительный выпуск", FAILED, feed=lambda base: release(base, prerelease=True), failure=MISSING),
    Case("странный номер", FAILED, feed=lambda base: release(base, tag_name="v0.2-beta"), failure=MISSING),
    Case("нет суммы", FAILED, feed=lambda base: release(base, asset={"digest": None}), failure=MISSING),
    Case("файл с чужого адреса", FAILED, feed=lambda base: release(base, asset={"browser_download_url": "http://evil.example/a.ipa"}), failure=MISSING),
    Case("файл ещё загружается", FAILED, feed=lambda base: release(base, asset={"state": "starter"}), failure=MISSING),
    Case("нет файлов", FAILED, feed=lambda base: release(base, assets=[]), failure=MISSING),
    Case("ответ оборван", FAILED, feed=lambda base: release(base)[:-20], failure=MISSING),
    Case("не JSON", FAILED, feed=lambda base: b"<html>", failure=MISSING),
    Case("глубокая вложенность", FAILED, feed=lambda base: b'{"a":' + b"[" * 200_000, failure=MISSING),
    Case("слишком длинный ответ", FAILED, feed=lambda base: b" " * 1_200_000 + release(base), failure=MISSING),
    Case("выпусков нет", FAILED, status=404, feed=release, failure=MISSING),
    Case("превышен предел запросов", FAILED, status=403, feed=release, failure=BUSY),
    Case("сбой сервера", FAILED, status=500, feed=release, failure=NETWORK, minimum_requests=2),
]


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, *arguments):
        pass


class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        case = self.server.case
        base = f"http://127.0.0.1:{self.server.server_port}"
        if self.path == "/feed":
            if case.feed:
                case.requests.append(self.path)
            return self.answer(case.status, case.feed(base) if case.feed else release(base, case.contents))
        case.requests.append(self.path)
        wanted = re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range", ""))
        case.reply(self, case, int(wanted[1]) if wanted else 0, len(case.requests))

    def answer(self, status, body, start=0, limit=None, pause=0):
        self.send_response(status)
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{start + len(body) - 1}/{start + len(body)}")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if limit is not None and limit < len(body):
            self.wfile.write(body[:limit])
            self.close_connection = True
        elif pause:
            for position in range(0, len(body), 65536):
                self.wfile.write(body[position:position + 65536])
                time.sleep(pause)
        else:
            self.wfile.write(body)

    def log_message(self, *arguments):
        pass


def run(program, case):
    server = Server(("127.0.0.1", 0), Site)
    server.case = case
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    with tempfile.TemporaryDirectory(prefix="matterhorn-update-") as directory:
        target = case.target or os.path.join(directory, "update", "Matterhorn.ipa")
        os.makedirs(os.path.join(directory, "update"))
        if case.partial:
            with open(target, "wb") as file:
                file.write(case.partial)
        host = subprocess.Popen([program, "--control", "--data", directory], stdin=subprocess.PIPE, stderr=subprocess.PIPE, text=True, errors="replace")
        watchdog = threading.Timer(40, host.kill)
        watchdog.start()

        def send(text):
            try:
                host.stdin.write(text + "\n")
                host.stdin.flush()
            except BrokenPipeError:
                pass

        def states():
            for line in host.stderr:
                if found := re.search(r"update phase=(\d) failure=(\d) received=(\d+) size=(\d+) version=(\S*) information=(\d+)", line):
                    yield tuple(int(value) for value in found.groups()[:4]) + (found[5], int(found[6]))

        send(f"update check {base}/feed {base}/packages/")
        problem = None
        final = None
        for state in states():
            phase, failure, received, size, version, information = state
            if phase == CHECKED and not case.feed:
                send(f"update download {target}")
            elif phase == DOWNLOADING and case.cancel and received:
                send("update cancel")
                send("quit")
                host.stdin.close()
            elif phase in (CHECKED, DOWNLOADED, FAILED):
                final = state
                break
        if not host.stdin.closed:
            send("quit")
        try:
            host.stdin.close()
        except BrokenPipeError:
            pass
        host.wait()
        watchdog.cancel()
        if (final and final[0]) != case.expected:
            problem = f"итог {final}"
        elif final and final[1] != case.failure:
            problem = f"причина {final[1]} вместо {case.failure}"
        elif case.expected == DOWNLOADED and (open(target, "rb").read() != case.contents or final[5] != len(INFORMATION)):
            problem = "файл отличается"
        elif case.expected == CHECKED and final[4] != "0.2.0":
            problem = f"номер {final[4]}"
        elif len(case.requests) < case.minimum_requests:
            problem = f"запросов {len(case.requests)}"
        elif host.returncode != 0:
            problem = f"программа закончила с {host.returncode}"
    server.shutdown()
    return problem


def main():
    program = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "build/host/release/matterhorn")
    cases = [case for case in CASES if len(sys.argv) < 3 or sys.argv[2] in case.name]
    passed = 0
    with ThreadPoolExecutor(6) as pool:
        for case, problem in zip(cases, pool.map(lambda case: run(program, case), cases)):
            passed += problem is None
            if problem:
                print(f"нет  {case.name}: {problem}", flush=True)
    print(f"{passed} из {len(cases)}")
    return 0 if passed == len(cases) else 1


sys.exit(main())
