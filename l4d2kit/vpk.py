"""Reads Valve's VPK archives and KeyValues text files."""
import re, struct


class Vpk:
    """File list of one archive. For the game's own multi-part archives, give the _dir.vpk file."""

    def __init__(self, path):
        self.path, self.files = path, {}
        with open(path, "rb") as f:
            magic, version, size = struct.unpack("<III", f.read(12))
            if magic != 0x55AA1234:
                raise ValueError("not a VPK file")
            start = 28 if version == 2 else 12
            f.seek(start)
            tree = f.read(size)
        self.data, pos = start + size, 0

        def text():
            nonlocal pos
            end = tree.index(b"\0", pos)
            s, pos = tree[pos:end], end + 1
            return s.decode("utf-8", "replace")

        while ext := text():
            while folder := text():
                while name := text():
                    _, extra, archive, offset, length, _ = struct.unpack_from("<IHHIIH", tree, pos)
                    pos += 18
                    head = tree[pos:pos + extra]
                    pos += extra
                    full = f"{name}.{ext}" if folder == " " else f"{folder}/{name}.{ext}"
                    self.files[full.lower()] = (head, archive, offset, length)

    def read(self, name, limit=16 << 20):
        head, archive, offset, length = self.files[name]
        if not length:
            return head
        inside = archive == 0x7FFF
        part = self.path if inside else re.sub(r"_dir\.vpk$", f"_{archive:03d}.vpk", self.path)
        with open(part, "rb") as f:
            f.seek(offset + (self.data if inside else 0))
            return head + f.read(min(length, limit))

    def maps(self):
        """Names of the maps inside."""
        return [m.group(1) for name in sorted(self.files) if (m := re.fullmatch(r"maps/([^/]+)\.bsp", name))]

    def missions(self):
        """Contents of each missions/*.txt as nested dictionaries."""
        for name in sorted(self.files):
            if re.fullmatch(r"missions/[^/]+\.txt", name):
                mission = parse_kv(decode(self.read(name, 1 << 20))).get("mission")
                if isinstance(mission, dict):
                    yield mission


def decode(raw):
    utf16 = raw[:2] in (b"\xff\xfe", b"\xfe\xff")
    return raw.decode("utf-16" if utf16 else "utf-8-sig", "replace")


def parse_kv(text):
    """Minimal KeyValues reader. Keys are lower-cased."""
    token = re.compile(r'//[^\n]*|"([^"]*)"|([{}])|([^\s{}"]+)')
    root, key = {}, None
    stack = [root]
    for m in token.finditer(text):
        if m.group(0).startswith("//"):
            continue
        brace = m.group(2)
        value = m.group(1) if m.group(1) is not None else m.group(3)
        if brace == "{":
            child = stack[-1].setdefault((key or "").lower(), {})
            stack.append(child if isinstance(child, dict) else {})
            key = None
        elif brace == "}":
            if len(stack) > 1:
                stack.pop()
            key = None
        elif key is None:
            key = value
        elif value.startswith("[$"):
            pass
        else:
            stack[-1][key.lower()] = value
            key = None
    return root


def clean(text):
    return "".join(c for c in str(text) if c.isprintable()).strip()


def coop_chapters(mission):
    """The co-op chapters of a mission, in order. Empty if it has no co-op mode."""
    modes = mission.get("modes")
    coop = modes.get("coop") if isinstance(modes, dict) else None
    if not isinstance(coop, dict):
        return []
    found = [(int(n), c) for n, c in coop.items()
             if n.isdigit() and isinstance(c, dict) and isinstance(c.get("map"), str)]
    return [c for _, c in sorted(found, key=lambda pair: pair[0])]
