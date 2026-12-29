"""Checks the kit without the game. Run with:  python3 -m unittest discover tests"""
import io, json, os, re, shutil, struct, subprocess, sys, tempfile, unittest

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
from l4d2kit import api, conf, matches, updates, web
from l4d2kit.campaigns import OFFICIAL, Library


def text(*path):
    with open(os.path.join(ROOT, *path), encoding="utf-8") as f:
        return f.read()


def vpk(files):
    """A small VPK archive with everything inside one file."""
    tree, data = b"", b""
    for name, body in files.items():
        folder, _, rest = name.rpartition("/")
        stem, _, ext = rest.rpartition(".")
        tree += f"{ext}\0{folder}\0{stem}\0".encode() + struct.pack("<IHHIIH", 0, 0, 0x7FFF, len(data), len(body), 0xFFFF) + b"\0\0"
        data += body
    tree += b"\0"
    return struct.pack("<III", 0x55AA1234, 1, len(tree)) + tree + data


class Folder(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def put(self, name, body, mode=0o644):
        path = os.path.join(self.dir, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb" if isinstance(body, bytes) else "w") as f:
            f.write(body)
        os.chmod(path, mode)
        return path


class Settings(Folder):
    def setUp(self):
        super().setUp()
        self.game = os.path.join(self.dir, "game")
        self.put("game/srcds_run", "#!/bin/sh\n", 0o755)
        os.makedirs(os.path.join(self.game, "left4dead2/cfg/sourcemod"))
        os.makedirs(os.path.join(self.dir, "kit"))
        for name in ("l4d2.sh", "scripts", "l4d2kit"):
            path = os.path.join(ROOT, name)
            (shutil.copytree if os.path.isdir(path) else shutil.copy2)(path, os.path.join(self.dir, "kit", name))
        self.example = re.sub(r'^INSTALL_DIR=.*$', f'INSTALL_DIR="{self.game}"', text("settings.example.conf"), flags=re.M)

    def run_kit(self, **changes):
        body = self.example
        for key, value in changes.items():
            body, n = re.subn(rf"^{key}=.*$", f'{key}="{value}"', body, flags=re.M)
            self.assertEqual(n, 1, f"{key} is missing from settings.example.conf")
        self.put("kit/settings.conf", body)
        return subprocess.run([os.path.join(self.dir, "kit/l4d2.sh"), "live"], capture_output=True, text=True)

    def test_example_works(self):
        self.assertEqual(self.run_kit().returncode, 0)

    def test_scripts_accept_every_choice_on_the_page(self):
        for key, (pattern, _) in conf.RULES.items():
            if re.fullmatch(r"[A-Za-z0-9|]+", pattern):
                for value in pattern.split("|"):
                    p = self.run_kit(**{key: value})
                    self.assertEqual(p.returncode, 0, f"{key}={value}: {p.stderr}")

    def test_scripts_refuse_bad_values(self):
        for key, value in {"ZOMBIE_PERCENT": "999", "SPECIALS": "7", "MAP_VOTE": "maybe", "MATCH_LOG": "1",
                           "MAX_PLAYERS": "40", "PORT": "80", "SERVER_NAME": "a;b"}.items():
            self.assertNotEqual(self.run_kit(**{key: value}).returncode, 0, f"{key}={value}")

    def test_page_and_scripts_know_the_same_settings(self):
        lists = text("web", "js", "settings.js")
        live = set(re.findall(r'"(\w+)"', re.search(r"const LIVE = \[(.*?)\]", lists).group(1)))
        free = set(re.findall(r'"(\w+)"', re.search(r"const NO_RESTART = \[(.*?)\]", lists).group(1)))
        self.assertEqual(live, api.LIVE)
        self.assertEqual(free | {"WORKSHOP"}, api.NO_RESTART)
        for key in conf.RULES:
            self.assertRegex(text("settings.example.conf"), rf"(?m)^{key}=")
            self.assertIn(f'name="{key}"', text("web", "index.html"))


class Maps(Folder):
    MISSION = '''"mission" { "Name" "Test" "DisplayTitle" "My  Test	Map" "modes" { "coop" {
        "1" { "Map" "tm1_start" "DisplayName" "Start" } "2" { "Map" "tm2_end" "DisplayName" "End" } } } }'''

    def test_list_for_votes(self):
        self.put("left4dead2/addons/test.vpk", vpk({"missions/test.txt": self.MISSION.encode()}))
        out = os.path.join(self.dir, "list.txt")
        Library(self.dir).write(out)
        with open(out) as f:
            lines = [line.rstrip("\n").split("\t") for line in f]
        self.assertEqual(len(lines), len(OFFICIAL) + 1)
        self.assertTrue(all(len(line) == 4 for line in lines))
        self.assertEqual(lines[-1][:2] + lines[-1][3:], ["tm1_start", "1", ",tm1_start,tm2_end,"])

    def test_damaged_file_is_skipped(self):
        self.put("left4dead2/addons/bad.vpk", b"\x34\x12\xaa\x55broken")
        self.assertEqual(len(Library(self.dir).list()), len(OFFICIAL))


class Recap(Folder):
    LOG = """chapter\t1000\tc8m1_apartment\tlost\tNormal\t300
player\t11\tAnna\t50\t1\t0\t100\t3\t2\t1\t1\t1
player\t22\tBo\t5\t0\t0\t80\t2\t0\t0\t2\t1
hit\t11\t22\t40
hit\t11\tbot\t10
hit\t22\t11\t5
chapter\t2000\tc8m1_apartment\tdone\tNormal\t900
player\t11\tAnna B\t10\t0\t1\t10\t0\t0\t0\t0\t0
chapter\t3000\tc8m2_subway\twon\tNormal\t900
player\t22\tBo\t0\t0\t0\t10\t0\t0\t0\t0\t0
chapter\t4000\tc8m1_apartment\tleft\tNormal\t100
player\t22\tBo\t0\t0\t0\t1\t0\t0\t0\t0\t0
player\t33\thalf a line"""

    def test_recap(self):
        self.put(f"{matches.FOLDER}/2026-12.txt", self.LOG)
        self.put(f"{matches.FOLDER}/notes.txt", "x")
        self.assertEqual(matches.months(self.dir), ["2026-12"])
        r = matches.recap(self.dir, "2026-12", lambda m: m[:2])
        first = r["people"][0]
        self.assertEqual((first["name"], first["damage"], first["kills"], first["target"]),
                         ("Anna B", 60, 1, {"name": "Bo", "damage": 40}))
        self.assertEqual([(m["result"], m["wipes"]) for m in r["matches"]], [("left", 0), ("won", 1)])
        self.assertNotIn("11", json.dumps(list(r["people"][0].values())[-2:]))

    def test_nothing_yet(self):
        self.assertEqual(matches.months(self.dir), [])
        self.assertEqual(matches.recap(self.dir, "", str), {"people": [], "matches": []})


class Updates(Folder):
    def ask(self, answer):
        u = updates.Updates()
        u.ask(self.dir, lambda url, timeout: io.BytesIO(json.dumps({"response": answer}).encode()))
        return u

    def test_notice(self):
        self.assertIsNone(updates.Updates().state(self.dir)["update"])
        self.put("left4dead2/steam.inf", "PatchVersion=2.2.4.3\r\n")
        old = self.ask({"success": True, "up_to_date": False, "required_version": 2244})
        self.assertEqual(old.state(self.dir), {"version": "2.2.4.3", "update": True})
        self.put("left4dead2/steam.inf", "PatchVersion=2.2.4.4\n")   # the notice goes away right after updating
        self.assertFalse(old.state(self.dir)["update"])
        self.assertFalse(self.ask({"success": True, "up_to_date": True}).state(self.dir)["update"])
        self.assertIsNone(self.ask({"success": False}).state(self.dir)["update"])


class Private(unittest.TestCase):
    def test_page_only_serves_the_web_folder(self):
        for path in web.static_files().values():
            self.assertTrue(os.path.realpath(path).startswith(os.path.join(ROOT, "web") + os.sep))

    @unittest.skipUnless(os.path.isdir(os.path.join(ROOT, ".git")), "not a git folder")
    def test_no_private_files_in_git(self):
        listed = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
        self.assertFalse({"settings.conf", "invite.html", "invite-link.txt"} & set(listed))


if __name__ == "__main__":
    unittest.main()
