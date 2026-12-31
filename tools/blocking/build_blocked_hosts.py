import argparse
import pathlib
import re
import struct

HOST = re.compile(r"[a-z0-9_-]+(?:\.[a-z0-9_-]+)+")
HOST_RULE = re.compile(r"\|\|([^/^$|*]+)\^(?:\$third-party)?")
LOCAL_HOSTS = {"localhost", "localhost.localdomain"}


def host_hash(text):
    value = 0xCBF29CE484222325
    for byte in text.encode("ascii"):
        value = (value ^ byte) * 0x100000001B3 & 0xFFFFFFFFFFFFFFFF
    return value


def exact_hosts(path):
    for line in path.read_text("utf-8").splitlines():
        fields = line.split("#", 1)[0].split()
        for name in fields[1:]:
            name = name.lower()
            if name not in LOCAL_HOSTS and HOST.fullmatch(name):
                yield name


def hosts_with_subdomains(path):
    for line in path.read_text("utf-8").splitlines():
        rule = HOST_RULE.fullmatch(line.strip())
        if rule and HOST.fullmatch(rule[1].lower()):
            yield rule[1].lower()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hosts", type=pathlib.Path, required=True)
    parser.add_argument("--rules", type=pathlib.Path, required=True)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    options = parser.parse_args()
    hashes = {host_hash(name) for name in exact_hosts(options.hosts)}
    hashes.update(host_hash("." + name) for name in hosts_with_subdomains(options.rules))
    if not hashes:
        raise SystemExit("The lists contain no hosts")
    options.output.parent.mkdir(parents=True, exist_ok=True)
    options.output.write_bytes(struct.pack(f"<{len(hashes)}Q", *sorted(hashes)))


main()
