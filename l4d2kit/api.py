"""What the control page can ask for. Each function answers one address in GET or POST below."""
import os, re, subprocess, threading, time
from urllib.parse import parse_qs, urlparse

from . import game, matches
from .campaigns import Library
from .conf import HERE, SCRIPT, UserError, change_conf, read_conf, write_conf
from .invite import numeric
from .jobs import Job
from .reload import Reload
from .updates import Updates
from .wake import Wake
from .web import SESSION_SECONDS

# Changing these doesn't need a restart of the game.
NO_RESTART = {"WORKSHOP", "SERVER_ADDRESS", "STOP_WHEN_EMPTY", "WAKE_ON_JOIN"}
# These are loaded into the running game straight away.
LIVE = {"ZOMBIE_MODE", "ZOMBIE_PERCENT", "CHALLENGE", "SPECIALS", "MAP_VOTE", "MATCH_LOG"}

jobs, launcher = Job(), game.Launcher()
idle, library, updates = game.Idle(jobs), None, Updates()
wake = Wake(on_wake=idle.reset)
reload = Reload(may_restart=lambda: not jobs.info["running"] and not launcher.target)
with open(os.path.join(HERE, "VERSION"), encoding="utf-8") as f:
    KIT = f.read().strip()


def start(install):
    """Called once by webui.py."""
    global library
    game.install, library = install, Library(install)
    threading.Thread(target=idle.watch, daemon=True).start()
    threading.Thread(target=watch_address, daemon=True).start()
    threading.Thread(target=updates.watch, args=(install,), daemon=True).start()
    threading.Thread(target=wake.watch, daemon=True).start()
    threading.Thread(target=reload.watch, daemon=True).start()


# ----- login -----

def login(h):
    token = h.auth.login(h.client_address[0], str(h.body().get("password", "")))
    h.reply(200, {"ok": True}, headers=[(
        "Set-Cookie", f"l4d2={token}; HttpOnly; SameSite=Strict; Path=/; Max-Age={SESSION_SECONDS}")])


def logout(h):
    h.auth.logout(h.token())
    h.reply(200, {"ok": True})


# ----- the game -----

def state(h):
    conf = read_conf()[1]
    h.reply(200, {**game.game_state(), "name": conf["SERVER_NAME"], "slots": int(conf["MAX_PLAYERS"] or 8),
                  "next": launcher.target, "job": jobs.info, "kit": KIT, "build": reload.build,
                  "wakes": wake.listening, **updates.state(game.install),
                  "stops_in": idle.minutes_left(int(conf["STOP_WHEN_EMPTY"]), time.monotonic())})


def power(h):
    action = h.body().get("action")
    if action not in ("start", "stop", "restart"):
        raise UserError("Unknown action")
    idle.reset()
    launcher.cancel()
    if not game.set_power(action):
        raise UserError("The server's system refused. Run ./l4d2.sh web on the server to repair access.")
    h.reply(200, {"ok": True})


def play(h):
    """Go to a map. Starts the server first if it's off."""
    name = str(h.body().get("map", ""))
    if name not in library.maps():
        raise UserError("That map isn't installed on the server")
    idle.reset()
    if game.game_state()["power"] != "on":
        if not launcher.start(name):
            raise UserError("The server's system refused. Run ./l4d2.sh web on the server to repair access.")
    else:
        launcher.cancel()
        game.ask_game(f"changelevel {name}")
    h.reply(200, {"ok": True})


def kick(h):
    ident = h.body().get("id")
    if type(ident) is not int or ident < 1:
        raise UserError("Unknown player")
    game.ask_game(f"kickid {ident} Kicked by the host")
    h.reply(200, {"ok": True})


def command(h):
    text = str(h.body().get("command", "")).strip()
    if not text or len(text) > 400 or not text.isprintable():
        raise UserError("Enter one command, up to 400 characters")
    h.reply(200, {"output": game.ask_game(text)})


def logs(h):
    p = subprocess.run(["journalctl", "-u", game.SERVICE, "-n", "200", "-o", "cat", "--no-pager"],
                       capture_output=True, text=True, errors="replace", timeout=10)
    h.reply(200, {"text": p.stdout or p.stderr})


# ----- maps and pictures -----

def maps(h):
    h.reply(200, {"campaigns": library.list()})


def picture(h):
    """/api/picture?kind=poster|tile|chapter&map=<map name>"""
    query = parse_qs(urlparse(h.path).query)
    found = library.picture(query.get("kind", [""])[0], query.get("map", [""])[0])
    if not found:
        return h.reply(404, {"error": "No picture"})
    h.reply(200, found, "application/octet-stream", cache="private, max-age=86400")


def sync(h):
    if not read_conf()[1]["WORKSHOP"]:
        raise UserError("Paste a Workshop link first")
    jobs.start("Downloading maps", ["maps"])
    h.reply(200, {"ok": True})


# ----- settings -----

def settings(h):
    h.reply(200, read_conf()[1])


def save(h):
    changes = h.body()
    if jobs.info["running"]:
        raise UserError(f"Wait for this to finish first: {jobs.info['title']}")
    old, changed = change_conf(changes)
    restart = bool(changed - NO_RESTART - LIVE)
    if restart:
        # If the server can't use the new settings, put the previous ones back.
        jobs.start("Applying settings", ["settings"], on_fail=lambda: write_conf(old))
    elif changed & LIVE:
        apply_live(old)
    h.reply(200, {"changed": len(changed), "applying": restart})


def apply_live(old):
    p = subprocess.run([SCRIPT, "live"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
    if p.returncode:
        write_conf(old)
        raise UserError(p.stderr.replace("ERROR: ", "").strip() or "Could not change the game")
    if game.game_state()["power"] != "off":
        try:
            game.rcon("exec sourcemod/l4d2_challenge.cfg;exec sourcemod/l4d2_mapvote.cfg;exec sourcemod/l4d2_matchlog.cfg")
        except OSError:
            raise UserError("Saved. The game isn't answering right now, so this starts with the next map.")


# ----- the monthly recap -----

def recap(h):
    """/api/recap?month=2026-12, or the newest month without it"""
    found = matches.months(game.install)
    month = parse_qs(urlparse(h.path).query).get("month", [""])[0]
    if month not in found:
        month = found[0] if found else ""
    first = {ch["map"]: c["map"] for c in library.list() for ch in c["chapters"]}
    h.reply(200, {"months": found, "month": month, **matches.recap(game.install, month, lambda name: first.get(name, name))})


# ----- inviting friends -----

def invite(h):
    p = subprocess.run([SCRIPT, "invite"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
    if p.returncode:
        raise UserError(p.stderr.replace("ERROR: ", "").strip() or "Could not create the invite page")
    with open(os.path.join(HERE, "invite.html"), "rb") as f:
        h.reply(200, f.read(), "text/html; charset=utf-8",
                [("Content-Disposition", 'attachment; filename="invite.html"')])


def link(h):
    """The secret link in invite-link.txt, or "" if there is none. See docs/invite-link.md."""
    try:
        with open(os.path.join(HERE, "invite-link.txt"), encoding="utf-8") as f:
            url = f.read(300).strip()
    except OSError:
        url = ""
    h.reply(200, {"url": url if re.fullmatch(r"https://[A-Za-z0-9.-]+(:\d+)?/[A-Za-z0-9/_-]+", url) else ""})


def watch_address():
    """Make the invite page again when the public address behind SERVER_ADDRESS has changed."""
    while True:
        try:
            address = read_conf()[1]["SERVER_ADDRESS"]
            number = numeric(address) if address else ""
            with open(os.path.join(HERE, "invite.html"), encoding="utf-8") as f:
                current = f"steam://connect/{number}:" in f.read()
            if number and number != address and not current and not jobs.info["running"]:
                subprocess.run([SCRIPT, "invite"], stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass   # try again next time
        time.sleep(300)


GET = {"/api/state": state, "/api/logs": logs, "/api/maps": maps, "/api/picture": picture,
       "/api/settings": settings, "/api/invite": invite, "/api/link": link,
       "/api/recap": recap}
POST = {"/api/login": login, "/api/logout": logout, "/api/power": power, "/api/play": play, "/api/kick": kick,
        "/api/command": command, "/api/settings": save, "/api/sync": sync}
