"""Talks to the game server: its state, commands, and turning it on and off."""
import os, re, socket, struct, subprocess, sys, threading, time

from .conf import UserError, read_conf

SERVICE = "l4d2"
install = ""   # folder of the game server, set by webui.py


def rcon(command, timeout=4):
    with open(os.path.join(install, "rcon-password")) as f:
        password = f.read().strip()
    port = read_conf()[2]

    def send(ident, kind, body):
        data = struct.pack("<ii", ident, kind) + body.encode() + b"\0\0"
        s.sendall(struct.pack("<i", len(data)) + data)

    def exactly(n):
        data = b""
        while len(data) < n:
            chunk = s.recv(n - len(data))
            if not chunk:
                raise ConnectionError("closed")
            data += chunk
        return data

    def receive():
        size = struct.unpack("<i", exactly(4))[0]
        if not 10 <= size <= 1 << 16:
            raise ConnectionError("bad packet")
        data = exactly(size)
        ident, kind = struct.unpack("<ii", data[:8])
        return ident, kind, data[8:-2]

    with socket.create_connection(("127.0.0.1", port), timeout=timeout) as s:
        send(1, 3, password)
        while True:
            ident, kind, _ = receive()
            if kind == 2:
                break
        if ident != 1:
            raise UserError("The game server refused the page's password. Run ./l4d2.sh settings on the server.")
        send(2, 2, command)
        send(3, 0, "")   # the server echoes this back once the reply is complete
        out = b""
        try:
            while True:
                ident, _, body = receive()
                if ident == 3:
                    break
                out += body
                s.settimeout(1)
        except (TimeoutError, ConnectionError):
            pass         # e.g. the server dropped the connection to change map
    return out.decode("utf-8", "replace")


def ask_game(command):
    try:
        return rcon(command)
    except OSError:
        raise UserError("The game server isn't answering. It may still be starting.")


PLAYER = re.compile(r'^#\s*(\d+)\s+(?:\d+\s+)?"(.*)"\s+(?:STEAM_\S+|\[U:\S+\])\s+([\d:]+)\s+(\d+)', re.M)


def is_active():
    return subprocess.run(["systemctl", "is-active", "--quiet", SERVICE]).returncode == 0


def game_state():
    state = {"power": "off", "map": "", "players": []}
    if not is_active():
        return state
    state["power"] = "starting"
    try:
        text = rcon("status", 2)
    except (OSError, UserError):
        return state
    m = re.search(r"^map\s*:\s*(\S+)", text, re.M)
    if m:
        state.update(power="on", map=m.group(1))
        state["players"] = [{"id": int(i), "name": n, "time": t, "ping": int(p)}
                            for i, n, t, p in PLAYER.findall(text)]
    return state


def set_power(action):
    return subprocess.run(["sudo", "-n", "systemctl", action, SERVICE], stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, timeout=120).returncode == 0


class Idle:
    """Stops the server once nobody has played for STOP_WHEN_EMPTY minutes."""

    def __init__(self, jobs):
        self.jobs, self.since = jobs, None   # since: when the server was first seen running empty

    def reset(self):
        self.since = None

    def minutes_left(self, limit, now):
        if not limit or self.since is None:
            return None
        return max(0, limit - int((now - self.since) // 60))

    def check(self, now):
        limit = int(read_conf()[1]["STOP_WHEN_EMPTY"])
        game = game_state()
        if not limit or game["power"] != "on" or game["players"] or self.jobs.info["running"]:
            self.reset()
        elif self.since is None:
            self.since = now
        elif now - self.since >= limit * 60:
            self.reset()
            print(f"Nobody played for {limit} minutes, stopping the server", flush=True)
            if not set_power("stop"):
                print("Could not stop the server", file=sys.stderr, flush=True)

    def watch(self):
        while True:
            time.sleep(60)
            try:
                self.check(time.monotonic())
            except Exception as e:   # keep watching whatever happens
                print(f"idle check: {type(e).__name__}: {e}", file=sys.stderr, flush=True)


class Launcher:
    """Starts the server and then moves it to the chosen map."""

    def __init__(self):
        self.lock, self.target, self.ticket = threading.Lock(), "", 0

    def cancel(self):
        with self.lock:
            self.target, self.ticket = "", self.ticket + 1

    def start(self, name):
        with self.lock:
            self.target, self.ticket = name, self.ticket + 1
            ticket = self.ticket
        if not set_power("start"):
            self.cancel()
            return False
        threading.Thread(target=self.follow, args=(name, ticket), daemon=True).start()
        return True

    def follow(self, name, ticket, limit=240, pause=3):
        end = time.monotonic() + limit
        while time.monotonic() < end:
            time.sleep(pause)
            state = game_state()
            with self.lock:
                if self.ticket != ticket:
                    return   # something else was chosen, or the server was stopped
            if state["power"] == "off":
                break
            if state["power"] == "on":
                if state["map"] != name:
                    try:
                        rcon(f"changelevel {name}")
                    except (OSError, UserError):
                        continue
                break
        with self.lock:
            if self.ticket == ticket:
                self.target = ""
