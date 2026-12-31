import base64
import json
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

from websockets.sync.client import connect


class Chrome:
    def __init__(self, arguments=()):
        self.directory = tempfile.mkdtemp(prefix="matterhorn-chrome-")
        self.process = subprocess.Popen(
            ["google-chrome", "--headless=new", "--disable-gpu", "--no-first-run", "--mute-audio", "--disable-background-networking",
             "--disable-component-update", "--disable-sync", "--remote-debugging-port=0", "--user-data-dir=" + self.directory, *arguments, "about:blank"],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        port = Path(self.directory) / "DevToolsActivePort"
        end = time.monotonic() + 30
        while not (port.exists() and port.read_text().count("\n") >= 1):
            if time.monotonic() > end:
                self.stop()
                raise TimeoutError("Chrome не запустился")
            time.sleep(0.05)
        number, path = port.read_text().split("\n")[:2]
        self.socket = connect("ws://127.0.0.1:%s%s" % (number, path), max_size=None)
        self.identifier = 0
        self.queue = []

    def stop(self):
        self.process.terminate()
        try:
            self.process.wait(10)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        shutil.rmtree(self.directory, ignore_errors=True)

    def send(self, method, parameters=None, session=None):
        self.identifier += 1
        message = {"id": self.identifier, "method": method, "params": parameters or {}}
        if session:
            message["sessionId"] = session
        self.socket.send(json.dumps(message))
        return self.identifier

    def receive(self, end):
        remaining = end - time.monotonic()
        if remaining <= 0:
            return None
        try:
            return json.loads(self.socket.recv(remaining))
        except TimeoutError:
            return None

    def call(self, method, parameters=None, session=None, limit=20):
        identifier = self.send(method, parameters, session)
        end = time.monotonic() + limit
        while True:
            message = self.receive(end)
            if message is None:
                raise TimeoutError(method)
            if message.get("id") == identifier:
                if "error" in message:
                    raise RuntimeError(method + ": " + message["error"]["message"])
                return message["result"]
            if "method" in message:
                self.queue.append(message)

    def events(self, end):
        while time.monotonic() < end():
            message = self.queue.pop(0) if self.queue else self.receive(min(end(), time.monotonic() + 0.25))
            if message is None:
                yield None
            elif "method" in message:
                yield message


class Tab:
    def __init__(self, chrome, width, height, ratio, agent):
        self.chrome = chrome
        self.target = chrome.call("Target.createTarget", {"url": "about:blank"})["targetId"]
        self.session = chrome.call("Target.attachToTarget", {"targetId": self.target, "flatten": True})["sessionId"]
        self.call("Page.enable")
        self.call("Runtime.enable")
        self.call("Emulation.setDeviceMetricsOverride", {"width": width, "height": height, "deviceScaleFactor": ratio, "mobile": True})
        self.call("Emulation.setTouchEmulationEnabled", {"enabled": True})
        self.call("Emulation.setUserAgentOverride", {"userAgent": agent, "acceptLanguage": "en-US,en"})

    def call(self, method, parameters=None):
        return self.chrome.call(method, parameters, self.session)

    def send(self, method, parameters=None):
        return self.chrome.send(method, parameters, self.session)

    def navigate(self, address):
        self.send("Page.navigate", {"url": address})

    def events(self, end):
        for event in self.chrome.events(end):
            if event is None or event.get("sessionId") == self.session:
                yield event

    def snapshot(self, path):
        Path(path).write_bytes(base64.b64decode(self.call("Page.captureScreenshot", {"format": "png"})["data"]))

    def close(self):
        self.chrome.call("Target.closeTarget", {"targetId": self.target})
