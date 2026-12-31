import json
import time

PIXEL = bytes.fromhex(
    "89504e470d0a1a0a0000000d4948445200000001000000010802000000907753de"
    "0000000c49444154789c63f8cfc0000003010100c9fe92ef0000000049454e44ae426082")


def main(request, response):
    token = request.GET.first(b"token")
    name = request.GET.first(b"name", b"").decode()
    if name:
        with request.server.stash.lock:
            log = request.server.stash.take(token) or []
            log.append({
                "name": name,
                "time": time.time(),
                "referrer": request.headers.get(b"referer", b"").decode("latin-1"),
                "mode": request.headers.get(b"sec-fetch-mode", b"").decode("latin-1"),
                "destination": request.headers.get(b"sec-fetch-dest", b"").decode("latin-1"),
            })
            request.server.stash.put(token, log)
    if b"read" in request.GET:
        with request.server.stash.lock:
            log = request.server.stash.take(token) or []
            request.server.stash.put(token, log)
        return [(b"Content-Type", b"application/json"), (b"Cache-Control", b"no-store")], json.dumps(log)
    time.sleep(float(request.GET.first(b"wait", b"0")))
    kind = request.GET.first(b"kind", b"image")
    if kind == b"page":
        return [(b"Content-Type", b"text/html; charset=utf-8")], request.GET.first(b"body")
    headers = [(b"Cache-Control", b"no-store"), (b"Access-Control-Allow-Origin", b"*")]
    status = int(request.GET.first(b"status", b"200"))
    padding = b"/*" + b" " * int(request.GET.first(b"size", b"0")) + b"*/"
    if kind == b"script":
        return status, headers + [(b"Content-Type", b"text/javascript")], b"(window.ran = window.ran || []).push('" + name.encode() + b"');" + request.GET.first(b"code", b"") + padding
    if kind == b"style":
        return status, headers + [(b"Content-Type", b"text/css")], request.GET.first(b"code", b"") + padding
    return status, headers + [(b"Content-Type", b"image/png")], PIXEL
