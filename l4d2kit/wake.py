"""Turns the game server on when someone joins while it's off.

While the game is off, this listens on the game's port. It answers Steam's question about the server, so the
Join button works, and starts the game when a player's game asks to connect. That game keeps trying for a
minute, and the server needs a few seconds, so the player gets in without clicking again."""
import errno, fcntl, hashlib, hmac, os, secrets, socket, struct, sys, time

from . import game
from .conf import read_conf
from .updates import installed

HEAD = b"\xff\xff\xff\xff"
INFO = HEAD + b"TSource Engine Query\0"
JOIN = HEAD + b"qconnect0x"
# systemd removes this folder when the game is off. Looking is much cheaper than asking systemctl.
RUNNING = f"/sys/fs/cgroup/system.slice/{game.SERVICE}.service"
LOOK, ASK, PAUSE = 0.5, 5, 30   # seconds: look for the folder, ask systemctl, wait after a failed start


def text(value):
    return value.encode("utf-8", "replace").replace(b"\0", b"") + b"\0"


def busy(install):
    """True while l4d2.sh is changing the game's files, such as during an update."""
    try:
        with open(os.path.join(install, ".busy")) as f:
            fcntl.flock(f, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except FileNotFoundError:
        return False
    except OSError:
        return True
    return False


class Wake:
    def __init__(self, on_wake=lambda: None):
        self.on_wake, self.secret = on_wake, secrets.token_bytes(16)
        self.sock, self.port, self.on, self.asked, self.not_before = None, 0, False, -ASK, 0

    @property
    def listening(self):
        return self.sock is not None

    def close(self):
        if self.sock:
            self.sock.close()
            self.sock = None

    def wanted(self):
        """Should this be listening now?"""
        now = time.monotonic()
        if os.path.exists(RUNNING) or busy(game.install) or now < self.not_before:
            self.asked = -ASK   # look at everything again afterwards
            return False
        if now - self.asked >= ASK:
            self.asked = now
            _, conf, port = read_conf()
            if port != self.port:
                self.close()
                self.port = port
            self.on = conf["WAKE_ON_JOIN"] == "on" and not game.is_active()
        return self.on

    def step(self):
        """One round: listen or let go of the port, and answer one message."""
        if not self.wanted():
            self.close()
            time.sleep(LOOK)
            return
        if not self.sock:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            try:
                s.bind(("0.0.0.0", self.port))
            except OSError as e:
                s.close()
                if e.errno != errno.EADDRINUSE:
                    raise
                time.sleep(LOOK)   # the game hasn't let go of it yet
                return
            s.settimeout(LOOK)
            self.sock = s
        try:
            data, sender = self.sock.recvfrom(2048)
        except TimeoutError:
            return
        self.answer(data, sender)

    def answer(self, data, sender):
        if data.startswith(INFO):
            # Send the longer answer only to an address that really asked, not to one someone made up.
            code = hmac.new(self.secret, sender[0].encode(), hashlib.sha256).digest()[:4]
            if data[len(INFO):] == code:
                self.sock.sendto(self.about(), sender)
            else:
                self.sock.sendto(HEAD + b"A" + code, sender)
        elif data.startswith(JOIN) and len(data) <= 40:
            self.start(sender)

    def about(self):
        conf = read_conf()[1]
        return (HEAD + b"I\x11" + text(conf["SERVER_NAME"]) + text(conf["START_MAP"]) + text("left4dead2")
                + text("Left 4 Dead 2") + struct.pack("<HBBB", 550, 0, int(conf["MAX_PLAYERS"] or 8), 0)
                + b"dl\0\1" + text(installed(game.install) or "2.0.0.0"))

    def start(self, sender):
        if busy(game.install):
            return
        self.close()   # the game needs the port
        print("Someone is joining, starting the server", flush=True)
        self.on_wake()
        self.asked = -ASK
        if game.set_power("start"):
            return
        self.not_before = time.monotonic() + PAUSE
        print("Could not start the server", file=sys.stderr, flush=True)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(("0.0.0.0", self.port))
            s.sendto(HEAD + b"9The server is off and could not start. Ask the host to check it.\n\0", sender)

    def watch(self):
        while True:
            try:
                self.step()
            except Exception as e:   # keep going whatever happens
                print(f"wake on join: {type(e).__name__}: {e}", file=sys.stderr, flush=True)
                self.close()
                time.sleep(ASK)
