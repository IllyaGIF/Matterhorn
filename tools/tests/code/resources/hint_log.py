import json


def main(request, response):
    token = request.GET.first(b"token")
    with request.server.stash.lock:
        log = request.server.stash.take(token) or []
        if b"read" not in request.GET:
            def header(name):
                return request.headers.get(name, b"").decode("latin-1")
            log.append({
                "method": request.method,
                "body": request.body.decode("latin-1"),
                "type": header(b"content-type"),
                "purpose": header(b"sec-purpose"),
                "to": header(b"ping-to"),
                "from": header(b"ping-from"),
                "referrer": header(b"referer"),
            })
        request.server.stash.put(token, log)
    if b"read" in request.GET:
        return [(b"Content-Type", b"application/json"), (b"Cache-Control", b"no-store")], json.dumps(log)
    return [(b"Content-Type", b"text/plain"), (b"Cache-Control", b"max-age=600")], "logged"
