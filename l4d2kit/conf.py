"""Reads, checks and changes settings.conf."""
import os, re

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONF = os.path.join(HERE, "settings.conf")
SCRIPT = os.path.join(HERE, "l4d2.sh")

# These characters have a special meaning in settings.conf (a shell file) or server.cfg.
TEXT = r'[^"$`\\;\x00-\x1f\x7f]'
ITEM = r"https://steamcommunity\.com/sharedfiles/filedetails/\?id=[0-9]{1,20}"
RULES = {
    "SERVER_NAME": (TEXT + "{1,60}", 'The server name can be up to 60 characters, without " $ ` \\ or ;'),
    "SERVER_PASSWORD": ("(?![+-])" + TEXT + "{0,60}", 'The password can be up to 60 characters, without " $ ` \\ or ;, and can\'t start with + or -'),
    "MAX_PLAYERS": (r"[4-9]|1[0-6]", "Player slots must be from 4 to 16"),
    "DIFFICULTY": ("Easy|Normal|Hard|Impossible", "Pick a difficulty from the list"),
    "GAME_MODE": ("coop|realism", "Pick a game mode from the list"),
    "START_MAP": (r"[A-Za-z0-9_-]{1,64}", "Pick a first map from the list"),
    "DEAD_ZOMBIES": ("fade|vanish|normal", "Pick what happens to dead zombies from the list"),
    "CHALLENGE": ("full|light|off", "Pick a group challenge from the list"),
    "ZOMBIE_MODE": ("auto|manual", "Pick automatic or manual zombies"),
    "ZOMBIE_PERCENT": (r"50|75|100|125|150|175|200|225|250", "Pick an amount of zombies from 50% to 250%"),
    "SPECIALS": ("auto|100|150|200|300", "Pick an amount of special infected from the list"),
    "MAP_VOTE": ("on|off", "Pick on or off for map votes"),
    "MATCH_LOG": ("on|off", "Pick on or off for the monthly recap"),
    "STOP_WHEN_EMPTY": (r"0|[1-9][0-9]{0,3}", "Pick when to stop from the list"),
    "WAKE_ON_JOIN": ("on|off", "Pick on or off for turning on when someone joins"),
    "ADMIN_STEAM_ID": (r"(STEAM_[01]:[01]:[0-9]{1,12})?", "A Steam ID looks like STEAM_1:0:12345678"),
    "WORKSHOP": (rf"({ITEM}( {ITEM}){{0,49}})?", "Paste Steam Workshop links, one per line (up to 50)"),
    "SERVER_ADDRESS": (r"[A-Za-z0-9.-]{0,253}", "Enter an IP address or domain name, without the port"),
}
NUMBERS = {"MAX_PLAYERS", "ZOMBIE_PERCENT", "STOP_WHEN_EMPTY"}


class UserError(Exception):
    """A message that is safe and useful to show on the page."""


def read_conf():
    with open(CONF, encoding="utf-8") as f:
        text = f.read()
    found = {}
    for key, quoted, bare in re.findall(r'^([A-Z_]+)=(?:"([^"\n]*)"|(\S*))', text, re.M):
        found[key] = quoted or bare
    values = {k: found.get(k, "") for k in RULES}
    values["DEAD_ZOMBIES"] = values["DEAD_ZOMBIES"] or "fade"
    values["CHALLENGE"] = values["CHALLENGE"] or "full"
    values["ZOMBIE_MODE"] = values["ZOMBIE_MODE"] or "auto"
    values["ZOMBIE_PERCENT"] = values["ZOMBIE_PERCENT"] or "100"
    values["SPECIALS"] = values["SPECIALS"] or "auto"
    values["MAP_VOTE"] = values["MAP_VOTE"] or "on"
    values["MATCH_LOG"] = values["MATCH_LOG"] or "on"
    values["STOP_WHEN_EMPTY"] = values["STOP_WHEN_EMPTY"] or "30"
    values["WAKE_ON_JOIN"] = values["WAKE_ON_JOIN"] or "on"
    return text, values, int(found.get("PORT") or 27015)


def write_conf(text):
    tmp = CONF + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with open(fd, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, CONF)


def change_conf(changes):
    """Validate and save. Returns (previous text, names of settings that changed)."""
    text, current, _ = read_conf()
    old, changed = text, set()
    for key, value in changes.items():
        if key not in RULES:
            raise UserError("Unknown setting")
        value = str(value).strip()
        if key == "WORKSHOP" and value:
            links = []
            for link in value.split():
                m = re.fullmatch(r"(\d{1,20})", link) or re.search(r"[?&]id=(\d{1,20})(?!\d)", link)
                links.append("https://steamcommunity.com/sharedfiles/filedetails/?id=" + m.group(1) if m else link)
            value = " ".join(dict.fromkeys(links))
        pattern, message = RULES[key]
        if not re.fullmatch(pattern, value):
            raise UserError(message)
        if value == current[key]:
            continue
        line = f"{key}={value}" if key in NUMBERS else f'{key}="{value}"'
        text, n = re.subn(rf"^{key}=.*$", lambda _: line, text, flags=re.M)
        if not n:
            text = text.rstrip("\n") + "\n" + line + "\n"
        changed.add(key)
    if changed:
        write_conf(text)
    return old, changed
