import http.server
import os
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

CLIP = bytes((index * 7 + index // 251) % 256 for index in range(3_000_000))
SEGMENT = CLIP[:400_000]
MASTER = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=500000,RESOLUTION=640x360\nlow/list.m3u8?key=a&b=1\n"
LIST = '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI="../key.bin"\n#EXTINF:4,\n/one.ts\n#EXTINF:4,\ntwo.ts\n#EXT-X-ENDLIST\n'
seen = []


class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.split("?")[0]
        seen.append((path, self.headers.get("Range"), self.headers.get("Referer"), self.headers.get("User-Agent")))
        if path.startswith("/page"):
            return self.reply(f'<!doctype html><video src="/{path[6:]}"></video>'.encode(), "text/html")
        if path == "/moved.mp4":
            self.send_response(302)
            self.send_header("Location", "/clip.mp4")
            self.send_header("Content-Length", "0")
            return self.end_headers()
        if path in ("/clip.mp4", "/broken.mp4"):
            wanted = self.headers.get("Range")
            first, last = 0, len(CLIP) - 1
            if wanted:
                start, end = wanted.split("=")[1].split("-")
                first, last = int(start), int(end) if end else last
            self.send_response(206 if wanted else 200)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Accept-Ranges", "bytes")
            if wanted:
                self.send_header("Content-Range", f"bytes {first}-{last}/{len(CLIP)}")
            self.send_header("Content-Length", str(last - first + 1))
            self.end_headers()
            body = CLIP[first:last + 1]
            if path == "/broken.mp4":
                self.wfile.write(body[:700_000])
                self.close_connection = True
                return
            return self.wfile.write(body)
        if path == "/master":
            return self.reply(MASTER.encode(), "application/x-mpegURL; charset=utf-8")
        if path == "/low/list.m3u8":
            return self.reply(LIST.encode(), "text/plain")
        if path == "/key.bin":
            return self.reply(b"0123456789abcdef", "application/octet-stream")
        if path in ("/one.ts", "/low/two.ts"):
            return self.reply(SEGMENT, "video/mp2t")
        self.reply(b"", "text/plain", 404)

    do_HEAD = do_GET

    def reply(self, body, kind, status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def log_message(self, *arguments):
        pass


class Server(http.server.ThreadingHTTPServer):
    def handle_error(self, *arguments):
        pass


def fetch(address, **headers):
    request = urllib.request.Request(address, headers={name.replace("_", "-"): value for name, value in headers.items()})
    with urllib.request.urlopen(request, timeout=8) as response:
        return response.status, response.headers, response.read()


def refusal(address):
    try:
        fetch(address)
    except urllib.error.HTTPError as error:
        return error.code


def main(browser):
    server = Server(("127.0.0.1", 0), Site)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    site = f"http://localhost:{server.server_port}"
    results = []

    def check(name, passed):
        results.append(passed)
        print("PASS" if passed else "FAIL", name)

    with tempfile.TemporaryDirectory() as folder, open(os.path.join(folder, "log"), "w+") as log:
        process = subprocess.Popen([browser, "--control", "--data", os.path.join(folder, "data")], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=log, text=True)

        def command(text):
            process.stdin.write(text + "\n")
            process.stdin.flush()

        def relayed(name):
            known = open(log.name).read().count("[relay] ")
            command(f"load {site}/page/{name}")
            for _ in range(80):
                found = [line[8:].strip() for line in open(log.name) if line.startswith("[relay] ")]
                if len(found) > known:
                    return found[-1]
                time.sleep(0.05)
            raise SystemExit(f"no relay address for {name}")

        command("media relay")
        address = relayed("clip.mp4")
        status, headers, body = fetch(address)
        check("whole file", status == 200 and body == CLIP and headers["Content-Type"] == "video/mp4" and headers["Content-Length"] == str(len(CLIP)))
        check("page is the referrer", any(entry[0] == "/clip.mp4" and (entry[2] or "").startswith(site) and entry[3] for entry in seen))
        status, headers, body = fetch(address, Range="bytes=1000-200999")
        check("range", status == 206 and body == CLIP[1000:201000] and headers["Content-Range"] == f"bytes 1000-200999/{len(CLIP)}")
        parts = [None] * 6

        def part(index):
            parts[index] = fetch(address, Range=f"bytes={index * 500000}-{index * 500000 + 499999}")[2]

        threads = [threading.Thread(target=part, args=(index,)) for index in range(6)]
        [thread.start() for thread in threads]
        [thread.join() for thread in threads]
        check("simultaneous ranges", b"".join(parts) == CLIP)
        with urllib.request.urlopen(address, timeout=8) as slow:
            start = slow.read(1000)
            time.sleep(0.5)
            check("slow reader", start + slow.read() == CLIP)
        for _ in range(20):
            urllib.request.urlopen(address, timeout=8).close()
        check("abandoned requests", fetch(address, Range="bytes=0-9")[2] == CLIP[:10])
        check("unknown address", refusal(address.rsplit("/", 1)[0] + "/77.mp4") == 404)
        check("wrong secret", refusal(address.replace(address.split("/")[3], "0" * 32)) == 404)

        check("redirect", fetch(relayed("moved.mp4"))[2] == CLIP)
        try:
            broken = len(fetch(relayed("broken.mp4"))[2]) == len(CLIP)
        except Exception:
            broken = False
        check("interrupted file is not reported as whole", not broken)
        check("missing file", refusal(relayed("missing.mp4")) == 404)

        _, headers, body = fetch(relayed("master"))
        lines = body.decode().split("\n")
        check("main playlist", headers["Content-Type"] == "application/vnd.apple.mpegurl" and lines[1].endswith("640x360") and lines[2].startswith("http://127.0.0.1:") and lines[2].endswith(".m3u8"))
        lines = fetch(lines[2])[2].decode().split("\n")
        key = lines[2].split('"')[1]
        check("playlist of parts", lines[2].startswith("#EXT-X-KEY:METHOD=AES-128,URI=") and fetch(key)[2] == b"0123456789abcdef")
        check("parts", fetch(lines[4])[2] == SEGMENT and fetch(lines[6])[2] == SEGMENT and lines[4].endswith(".ts"))

        old = lines[4]
        command(f"load {site}/page/clip.mp4")
        time.sleep(1)
        try:
            fetch(old)
            closed = False
        except Exception:
            closed = True
        check("closed with the page", closed)
        command("quit")
        process.stdin.close()
        check("clean exit", process.wait(10) == 0)
        errors = open(log.name).read()
        check("no memory errors", "AddressSanitizer" not in errors and "runtime error" not in errors)
    print(f"{sum(results)}/{len(results)}")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "build/host/release/matterhorn"))
