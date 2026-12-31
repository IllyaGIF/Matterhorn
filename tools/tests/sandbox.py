import os
import subprocess
import sys
from pathlib import Path

INSIDE = "MATTERHORN_TEST_SANDBOX"
MEMORY = "3G"


def enter(hosts, overlays=()):
    if os.environ.get(INSIDE):
        subprocess.run(["ip", "link", "set", "lo", "up"], check=True)
        return
    command = ["systemd-run", "--user", "--scope", "--quiet", "--collect", "-p", "MemoryMax=" + MEMORY, "-p", "MemorySwapMax=0",
               "-p", "OOMPolicy=continue", "nice", "-n", "15", "bwrap", "--dev-bind", "/", "/", "--unshare-net", "--unshare-pid", "--proc", "/proc", "--tmpfs", "/dev/shm",
               "--die-with-parent", "--uid", "0", "--gid", "0", "--cap-add", "ALL",
               "--setenv", INSIDE, "1", "--ro-bind", str(hosts), "/etc/hosts"]
    for source, target in overlays:
        command += ["--ro-bind", str(source), str(target)]
    script = str(Path(sys.argv[0]).resolve())
    sys.stdout.flush()
    os.execvp(command[0], command + ["--", sys.executable, script, *sys.argv[1:]])
