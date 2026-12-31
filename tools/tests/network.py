import argparse
import base64
import hashlib
import http.server
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
TIMEOUT = 40
MEGABYTES = 40
SPEED = 8 << 20
ACCEPT = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
EXPECTED = {
    "foreign": "TypeError",
    "allowed": "304",
    "validated": "first,first",
    "upload": f"{MEGABYTES} 0",
}

PAGE = """<!doctype html><script>
const tell = (name, value) => fetch("/tell/" + name, { method: "POST", body: `${value}` });
const other = "http://127.0.0.1:OTHER";
const attempt = async read => {
    try {
        return await read();
    } catch (error) {
        return error.name;
    }
};
(async () => {
    await tell("foreign", await attempt(async () => (await fetch(other + "/foreign")).status));
    await tell("allowed", await attempt(async () => (await fetch(other + "/allowed")).status));
    await tell("validated", await attempt(async () => {
        const texts = [];
        for (let turn = 0; turn < 2; ++turn)
            texts.push(await (await fetch(other + "/validated")).text());
        return texts;
    }));
    const socket = new WebSocket("ws://127.0.0.1:SOCKET/");
    let sent = 0, code = 0;
    socket.onclose = event => { code = event.code; };
    await new Promise(resolve => { socket.onopen = resolve; });
    const chunk = new Uint8Array(1 << 18);
    while (sent < MEGABYTES << 20 && !code) {
        while (sent < MEGABYTES << 20 && socket.bufferedAmount < 16 * chunk.length) {
            socket.send(chunk);
            sent += chunk.length;
        }
        await new Promise(resolve => setTimeout(resolve, 1));
    }
    while (socket.bufferedAmount && !code)
        await new Promise(resolve => setTimeout(resolve, 10));
    await tell("upload", `${sent >> 20} ${code}`);
})();
</script>"""


def drain(connection, received):
    request = b""
    while b"\r\n\r\n" not in request:
        request += connection.recv(4096)
    key = next(line.split(b": ")[1] for line in request.split(b"\r\n") if line.lower().startswith(b"sec-websocket-key"))
    connection.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: "
        + base64.b64encode(hashlib.sha1(key + ACCEPT).digest()) + b"\r\n\r\n")
    try:
        while data := connection.recv(1 << 16):
            received.append(len(data))
            time.sleep(len(data) / SPEED)
    except OSError:
        pass


def converse(binary):
    told, received, finished = {}, [], threading.Event()

    class Handler(http.server.BaseHTTPRequestHandler):
        def answer(self, status, body=b"", **headers):
            self.send_response(status)
            for name, value in headers.items():
                self.send_header(name.replace("_", "-"), value)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path == "/foreign":
                self.answer(304)
            elif self.path == "/allowed":
                self.answer(304, Access_Control_Allow_Origin="*")
            elif self.path == "/validated" and self.headers["If-None-Match"]:
                self.answer(304, ETag='"a"')
            elif self.path == "/validated":
                self.answer(200, b"first", ETag='"a"', Cache_Control="no-cache", Access_Control_Allow_Origin="*")
            else:
                self.answer(200, page.encode(), Content_Type="text/html")

        def do_POST(self):
            name = self.path.rsplit("/", 1)[1]
            told[name] = self.rfile.read(int(self.headers["Content-Length"])).decode()
            self.answer(204)
            if name == "upload":
                finished.set()

        def log_message(self, *arguments):
            pass

    servers = [http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) for _ in range(2)]
    for server in servers:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    listener = socket.socket()
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 16)
    listener.bind(("127.0.0.1", 0))
    listener.listen()
    threading.Thread(target=lambda: drain(listener.accept()[0], received), daemon=True).start()
    page = PAGE.replace("OTHER", str(servers[1].server_port)).replace("SOCKET/", f"{listener.getsockname()[1]}/").replace("MEGABYTES", str(MEGABYTES))
    with tempfile.TemporaryDirectory() as data:
        process = subprocess.Popen([binary, "--control", "--data", data], stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            process.stdin.write(f"load http://127.0.0.1:{servers[0].server_port}/\n".encode())
            process.stdin.flush()
            finished.wait(TIMEOUT)
        finally:
            process.kill()
            process.wait()
            for server in servers:
                server.shutdown()
    return told


def main():
    parser = argparse.ArgumentParser(description="Ответы 304 чужого сайта и долгая отправка через WebSocket")
    parser.add_argument("--binary", default=ROOT / "build/host/release/matterhorn")
    options = parser.parse_args()
    told = converse(options.binary)
    failed = False
    for name, expected in EXPECTED.items():
        failed |= told.get(name) != expected
        print(f"{name}: {told.get(name, 'нет ответа')}, ожидается {expected}")
    sys.exit(failed)


if __name__ == "__main__":
    main()
