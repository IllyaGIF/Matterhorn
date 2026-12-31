import os
import re
import sys
from pathlib import Path

ROOT = Path(os.environ["WPT_ROOT"])
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import localpaths  # noqa: E402,F401
from tools.serve import serve  # noqa: E402
from wptserve.response import ResponseHeaders  # noqa: E402

HTML = "http://www.w3.org/1999/xhtml"
SVG = "http://www.w3.org/2000/svg"
ROOT_TAG = re.compile(rb"<(?:\w+:)?(html|svg)\b(?:[^>\"']|\"[^\"]*\"|'[^']*')*>", re.I)
MARKUP = {b"application/xhtml+xml", b"image/svg+xml", b"text/xml", b"application/xml"}


def inject_markup(content, script):
    match = ROOT_TAG.search(content)
    if not match or match.group(0).endswith(b"/>"):
        return content
    namespace = SVG if match.group(1).lower() == b"svg" else HTML
    tag = b'<script xmlns="' + namespace.encode() + b'"><![CDATA[' + script + b"\ndocument.currentScript?.remove();]]></script>"
    return content[:match.end()] + tag + content[match.end():]


class ReadyInjector(serve.HtmlScriptInjectorHandlerWrapper):
    def __call__(self, request, response):
        super().__call__(request, response)
        if not isinstance(response.headers, ResponseHeaders):
            return response
        kind = response.headers.get("Content-Type")[0].split(b";")[0].strip()
        if kind in MARKUP and (isinstance(response.content, (bytes, str)) or hasattr(response.content, "read")):
            response.content = inject_markup(b"".join(response.iter_content(read_file=True)), self.inject)
        return response


def main():
    serve.HtmlScriptInjectorHandlerWrapper = ReadyInjector
    inject = os.environ.get("WPT_INJECT")
    serve.run(inject_script=inject, config_path=os.environ["WPT_CONFIG"], h2=True, alias_file=None, verbose=False)


if __name__ == "__main__":
    main()
