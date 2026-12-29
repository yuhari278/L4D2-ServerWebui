"""Runs slow l4d2.sh commands in the background, one at a time."""
import subprocess, threading

from .conf import SCRIPT, UserError


class Job:
    """One slow task at a time, such as downloading maps."""

    def __init__(self):
        self.lock = threading.Lock()
        self.info = {"id": 0, "title": "", "running": False, "ok": True, "output": ""}

    def start(self, title, args, on_fail=None):
        with self.lock:
            if self.info["running"]:
                raise UserError(f"Wait for this to finish first: {self.info['title']}")
            self.info = {"id": self.info["id"] + 1, "title": title, "running": True, "ok": True, "output": ""}
            info = self.info
        threading.Thread(target=self.run, args=(info, args, on_fail), daemon=True).start()

    def run(self, info, args, on_fail):
        ok = False
        try:
            p = subprocess.Popen([SCRIPT, *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True, errors="replace")
            for line in p.stdout:
                info["output"] = (info["output"] + line)[-20000:]
            ok = p.wait() == 0
        except OSError as e:
            info["output"] += f"Could not run l4d2.sh: {e}"
        if not ok and on_fail:
            on_fail()
        info["ok"] = ok
        info["running"] = False
