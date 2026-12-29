"""Every campaign the server can play, with chapter names and pictures from the game's own files."""
import os, re, struct, threading

from . import pictures
from .vpk import Vpk, clean, coop_chapters, decode, parse_kv

MAP_NAME = re.compile(r"[A-Za-z0-9_-]{1,64}")

# Order shown on the page, and what to show if the game's own files can't be read.
OFFICIAL = [
    ("c1", "c1m1_hotel", "Dead Center"), ("c2", "c2m1_highway", "Dark Carnival"),
    ("c3", "c3m1_plankcountry", "Swamp Fever"), ("c4", "c4m1_milltown_a", "Hard Rain"),
    ("c5", "c5m1_waterfront", "The Parish"), ("c6", "c6m1_riverbank", "The Passing"),
    ("c7", "c7m1_docks", "The Sacrifice"), ("c8", "c8m1_apartment", "No Mercy"),
    ("c9", "c9m1_alleys", "Crash Course"), ("c10", "c10m1_caves", "Death Toll"),
    ("c11", "c11m1_greenhouse", "Dead Air"), ("c12", "c12m1_hilltop", "Blood Harvest"),
    ("c13", "c13m1_alpinecreek", "Cold Stream"), ("c14", "c14m1_junkyard", "The Last Stand"),
]
GAME_FOLDERS = ("update", "left4dead2_dlc3", "left4dead2_dlc2", "left4dead2_dlc1", "left4dead2")
READ_ERRORS = (OSError, ValueError, KeyError, struct.error, AttributeError)


class Library:
    def __init__(self, install):
        self.install, self.lock = install, threading.Lock()
        self.archives, self.words, self.art = {}, None, {}

    # ----- files -----

    def archive(self, path):
        """An opened VPK, kept until the file changes. None if it can't be read."""
        try:
            stamp = os.stat(path).st_mtime_ns
        except OSError:
            return None
        if self.archives.get(path, (None,))[0] != stamp:
            try:
                self.archives[path] = (stamp, Vpk(path))
            except READ_ERRORS:
                self.archives[path] = (stamp, None)
        return self.archives[path][1]

    def game(self):
        paths = (os.path.join(self.install, d, "pak01_dir.vpk") for d in GAME_FOLDERS)
        return [a for a in map(self.archive, paths) if a]

    def text(self, value):
        """Replaces the game's text codes, such as #L4D360UI_CampaignName_C1, with English."""
        value = clean(value) if isinstance(value, str) else ""
        if not value.startswith("#"):
            return value
        if self.words is None:
            sources = [decode(a.read(name)) for a in self.game()
                       for name in ("resource/l4d360ui_english.txt", "resource/left4dead2_english.txt") if name in a.files]
            try:
                with open(os.path.join(self.install, "update", "resource", "l4d360ui_tu_english.txt"), "rb") as f:
                    sources.insert(0, decode(f.read()))
            except OSError:
                pass
            self.words = {}
            for source in sources:
                for k, v in re.findall(r'"([^"\n]+)"\s+"([^"\n]*)"', source):
                    self.words.setdefault(k.lower(), v)
        return clean(self.words.get(value[1:].lower(), ""))

    # ----- campaigns -----

    def describe(self, mission, archives):
        chapters = []
        for n, c in enumerate(coop_chapters(mission), 1):
            if not MAP_NAME.fullmatch(c["map"]):
                continue
            name = re.sub(r"^\d+\s*[:.]\s*", "", self.text(c.get("displayname")))
            if not name:   # uf1_boulevard -> Boulevard
                name = re.sub(r"^[A-Za-z]*\d+(m\d+)?_", "", c["map"]).replace("_", " ").capitalize()
            chapters.append({"map": c["map"], "name": name})
            self.art["chapter", c["map"]] = (archives, [c.get("image")])
        if not chapters:
            return None
        poster = mission.get("poster") if isinstance(mission.get("poster"), dict) else {}
        first = chapters[0]["map"]
        self.art["poster", first] = (archives, [poster.get("posterimage_widescreen"), poster.get("posterimage"),
                                                mission.get("image")])
        self.art["tile", first] = (archives, [mission.get("image"), coop_chapters(mission)[0].get("image")])
        return {"map": first, "title": self.text(mission.get("displaytitle")) or clean(mission.get("name", "")),
                "tagline": " ".join(self.text(poster.get("postertagline")).split()), "chapters": chapters}

    def list(self):
        with self.lock:
            game, known, out = self.game(), {}, []
            for archive in reversed(game):   # newer files replace older ones
                for name in archive.files:
                    if m := re.fullmatch(r"missions/campaign(\d+)\.txt", name):
                        known[f"c{m.group(1)}"] = (archive, name)
            for ident, first, title in OFFICIAL:
                found = None
                if ident in known:
                    try:
                        archive, name = known[ident]
                        found = self.describe(self.mission(archive, name), game)
                    except READ_ERRORS:
                        pass
                found = found or {"map": first, "title": title, "tagline": "",
                                  "chapters": [{"map": first, "name": "First chapter"}]}
                out.append({**found, "title": title, "custom": False, "missing": []})
            files, have, seen = self.addons(), self.game_maps(), set()
            for _, archive in files:   # a campaign can be split into parts, with its maps spread over several files
                have.update(archive.maps())
            for name, archive in files:
                try:
                    found = [self.describe(m, [archive, *game]) for m in archive.missions()]
                except READ_ERRORS:
                    continue
                for c in found:
                    if c and c["map"] not in seen:   # every part may bring the same list of chapters
                        seen.add(c["map"])
                        missing = [ch["map"] for ch in c["chapters"] if ch["map"].lower() not in have]
                        out.append({**c, "title": c["title"] or name[:-4], "custom": True, "missing": missing})
            return out

    def addons(self):
        """(name, archive) for every add-on that can be read."""
        folder = os.path.join(self.install, "left4dead2", "addons")
        names = sorted(n for n in os.listdir(folder) if n.endswith(".vpk")) if os.path.isdir(folder) else []
        return [(n, a) for n in names if (a := self.archive(os.path.join(folder, n)))]

    def game_maps(self):
        """Maps that aren't inside an add-on: the game's own, and any copied in by hand."""
        found = set()
        for d in GAME_FOLDERS:
            try:
                found.update(n[:-4].lower() for n in os.listdir(os.path.join(self.install, d, "maps")) if n.endswith(".bsp"))
            except OSError:
                pass
        return found

    @staticmethod
    def mission(archive, name):
        return parse_kv(decode(archive.read(name))).get("mission", {})

    def maps(self):
        return {ch["map"] for c in self.list() for ch in c["chapters"]}

    def write(self, path):
        """The list the !mapvote plugin reads. See plugins/l4d2_mapvote.sp."""
        lines = []
        for c in self.list():
            if c["missing"]:   # nobody could finish it
                continue
            maps = "," + ",".join(ch["map"] for ch in c["chapters"]) + ","
            lines.append(f"{c['map']}\t{int(c['custom'])}\t{' '.join(c['title'].split())[:60]}\t{maps[:1000]}\n")
        with open(path + ".new", "w", encoding="utf-8") as f:
            f.writelines(lines)
        os.replace(path + ".new", path)

    # ----- pictures -----

    def picture(self, kind, name):
        """A campaign's poster or tile (by its first map) or a chapter's photo, or None."""
        if not self.art:
            self.list()
        archives, images = self.art.get((kind, name), ((), ()))
        for image in images:
            if not isinstance(image, str) or not image:
                continue
            path = "materials/vgui/" + image.lower().replace("\\", "/").removeprefix("vgui/")
            for archive in archives:
                try:
                    return pictures.extract(archive.read(self.texture(archive, path)), 1024 if kind == "poster" else 512)
                except READ_ERRORS:
                    continue
        return None

    @staticmethod
    def texture(archive, path):
        """The .vtf behind a material. The .vmt file next to it can name a different one."""
        if path + ".vtf" in archive.files:
            return path + ".vtf"
        m = re.search(r'"?\$basetexture"?\s+"?([^"\s]+)', decode(archive.read(path + ".vmt")), re.I)
        return "materials/" + m.group(1).lower().replace("\\", "/").removesuffix(".vtf") + ".vtf" if m else ""
