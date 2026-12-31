import json
import os
import select
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MEMORY_LIMIT = 600 << 20
MARKER = "[console.log] MH-"


class Crash(Exception):
    pass


class Browser:
    def __init__(self, binary, width, height, ratio=1, preparation=()):
        self.binary = str(binary)
        self.size = (width, height, ratio)
        self.preparation = preparation
        self.process = None
        self.directory = None
        self.buffer = b""
        self.recent = []
        self.visits = 0

    def start(self):
        width, height, ratio = self.size
        self.directory = tempfile.mkdtemp(prefix="matterhorn-", dir="/dev/shm")
        self.process = subprocess.Popen(
            [self.binary, "--control", "--data", self.directory, "--width", str(width), "--height", str(height), "--pixel-ratio", str(ratio)],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, cwd=self.directory,
            env={**os.environ, "ASAN_OPTIONS": "detect_leaks=0:abort_on_error=1", "TZ": "UTC"})
        os.set_blocking(self.process.stderr.fileno(), False)
        self.buffer = b""
        self.visits = 0
        for command in self.preparation:
            self.send(command)

    def stop(self):
        if self.process:
            self.process.kill()
            self.process.wait()
            self.process.stdin.close()
            self.process.stderr.close()
            self.process = None
        if self.directory:
            shutil.rmtree(self.directory, ignore_errors=True)
            self.directory = None

    def send(self, line):
        try:
            self.process.stdin.write(line.encode() + b"\n")
            self.process.stdin.flush()
        except BrokenPipeError:
            pass

    def memory(self):
        with open("/proc/%d/statm" % self.process.pid) as sizes:
            return int(sizes.read().split()[1]) * os.sysconf("SC_PAGE_SIZE")

    def load(self, address, limit=200):
        if self.process and (self.visits >= limit or self.memory() > MEMORY_LIMIT):
            self.stop()
        if not self.process:
            self.start()
        self.visits += 1
        self.recent = []
        self.send("load " + address)

    def lines(self, deadline):
        descriptor = self.process.stderr.fileno()
        while True:
            end = self.buffer.find(b"\n")
            while end >= 0:
                line = self.buffer[:end].decode("utf-8", "replace")
                self.buffer = self.buffer[end + 1:]
                self.recent = [*self.recent[-40:], line[:400]]
                yield line
                end = self.buffer.find(b"\n")
            remaining = deadline() - time.monotonic()
            if remaining <= 0:
                return
            if not select.select([descriptor], [], [], remaining)[0]:
                return
            chunk = os.read(descriptor, 1 << 20)
            if not chunk:
                status = self.process.wait()
                raise Crash("exit %d" % status)
            self.buffer += chunk

    def events(self, deadline):
        for line in self.lines(deadline):
            if not line.startswith(MARKER):
                yield "LOG", None, line
                continue
            kind, _, payload = line[len(MARKER):].partition(" ")
            try:
                page, value = json.loads(payload)
            except ValueError:
                continue
            yield kind, page, value

    def snapshot(self, path, limit=8):
        self.send("snapshot %s" % path)
        end = time.monotonic() + limit
        for line in self.lines(lambda: end):
            if line.startswith("[host] snapshot "):
                return line.endswith(" complete")
        return False
