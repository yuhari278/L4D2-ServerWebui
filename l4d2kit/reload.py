"""Restarts the control page by itself when its files have changed, so an update needs no extra command."""
import hashlib, os, subprocess, sys, time

from .conf import HERE

EVERY = 5   # seconds


def fingerprint():
    """Changes when any file of the page changes."""
    found = hashlib.sha256()
    paths = [os.path.join(HERE, "webui.py"), os.path.join(HERE, "VERSION")]
    for top in ("l4d2kit", "web"):
        for folder, _, names in os.walk(os.path.join(HERE, top)):
            paths += [os.path.join(folder, n) for n in names if "__pycache__" not in folder]
    for path in sorted(paths):
        try:
            with open(path, "rb") as f:
                found.update(path.encode() + b"\0" + hashlib.sha256(f.read()).digest())
        except OSError:
            continue   # being replaced right now
    return found.hexdigest()[:12]


def loads():
    """Can Python load the new files? A half-copied or broken page must not replace a working one."""
    code = f"import sys; sys.dont_write_bytecode = True; sys.path.insert(0, {HERE!r}); import webui"
    return subprocess.run([sys.executable, "-I", "-c", code], stdin=subprocess.DEVNULL, capture_output=True,
                          timeout=30).returncode == 0


class Reload:
    def __init__(self, may_restart):
        self.may_restart, self.build = may_restart, fingerprint()
        self.last, self.refused = self.build, ""

    def ready(self):
        """True once there are new files, they have stopped changing, and they work."""
        now, before = fingerprint(), self.last
        self.last = now
        if now in (self.build, self.refused) or now != before or not self.may_restart():
            return False
        if loads():
            return True
        self.refused = now
        print("The page's new files don't work, so it keeps running the old ones", file=sys.stderr, flush=True)
        return False

    def watch(self):
        while True:
            time.sleep(EVERY)
            try:
                if self.ready():
                    print("The page's files have changed, restarting it", flush=True)
                    os.execv(sys.executable, sys.orig_argv)
            except Exception as e:   # try again next time
                print(f"reload: {type(e).__name__}: {e}", file=sys.stderr, flush=True)
