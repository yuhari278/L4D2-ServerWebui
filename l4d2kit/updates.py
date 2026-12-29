"""Knows whether Valve has released a newer version of the game than the one installed.

Asks Steam a few times a day. The question holds only the game's number and version."""
import json, os, re, time, urllib.request

URL = "https://api.steampowered.com/ISteamApps/UpToDateCheck/v1/?appid=550&version="
EVERY, RETRY = 6 * 3600, 1800


def installed(install):
    """The installed version, such as "2.2.4.3", or "" if it can't be read."""
    try:
        with open(os.path.join(install, "left4dead2", "steam.inf"), encoding="utf-8", errors="replace") as f:
            m = re.search(r"^PatchVersion=(\d+(?:\.\d+)*)", f.read(), re.M)
    except OSError:
        return ""
    return m.group(1) if m else ""


def number(version):
    return int(version.replace(".", "") or 0)


class Updates:
    def __init__(self):
        self.newest = 0   # 0 until Steam has answered

    def ask(self, install, get=urllib.request.urlopen):
        """Returns True once Steam has answered."""
        have = number(installed(install))
        if not have:
            return False
        try:
            with get(URL + str(have), timeout=20) as r:
                answer = json.load(r)["response"]
            if not answer["success"]:
                return False
            self.newest = have if answer["up_to_date"] else int(answer["required_version"])
        except (OSError, ValueError, KeyError, TypeError):
            return False
        return True

    def state(self, install):
        """update: True if there is a newer version, False if not, None if unknown."""
        version = installed(install)
        return {"version": version, "update": number(version) < self.newest if version and self.newest else None}

    def watch(self, install):
        while True:
            time.sleep(EVERY if self.ask(install) else RETRY)
