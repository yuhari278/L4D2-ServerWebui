"""Downloads Workshop maps to the server."""
import json, os, re, shutil, struct, sys, urllib.parse, urllib.request

from .campaigns import Library
from .vpk import Vpk, clean, coop_chapters

API = "https://api.steampowered.com/ISteamRemoteStorage/"
PREFIX = "l4d2sh_"   # only files with this prefix are ever replaced or removed


def workshop_id(link):
    m = re.fullmatch(r"\d+", link) or re.search(r"[?&]id=(\d+)", link)
    if not m:
        sys.exit("ERROR: WORKSHOP should be a Workshop link or its ID number")
    return m.group(1) if m.re.groups else m.group(0)


def workshop_ids(links):
    """IDs from one or more links or numbers, separated by spaces."""
    return list(dict.fromkeys(workshop_id(link) for link in links.split()))


def api(method, ids, count, timeout=60):
    data = {count: len(ids)}
    data.update({f"publishedfileids[{n}]": i for n, i in enumerate(ids)})
    body = urllib.parse.urlencode(data).encode()
    with urllib.request.urlopen(API + method + "/v1/", body, timeout=timeout) as r:
        return json.load(r)["response"]


def list_items(root):
    """IDs in a collection, including collections inside it. A single item returns itself."""
    items, todo, seen = [], [root], set()
    while todo:
        cid = todo.pop()
        if cid in seen:
            continue
        seen.add(cid)
        c = api("GetCollectionDetails", [cid], "collectioncount")["collectiondetails"][0]
        if c.get("result") != 1:
            if cid == root:
                return [root]
            raise RuntimeError(f"Steam could not read collection {cid}")
        for child in c.get("children", []):
            (todo if child.get("filetype") == 2 else items).append(child["publishedfileid"])
    return list(dict.fromkeys(items))


def details(ids):
    out = []
    for n in range(0, len(ids), 50):
        out += api("GetPublishedFileDetails", ids[n:n + 50], "itemcount")["publishedfiledetails"]
    return out


def download(url, dest, size):
    host = urllib.parse.urlparse(url)
    if host.scheme != "https" or not re.search(r"\.(steamusercontent\.com|steamstatic\.com|akamaihd\.net)$", host.hostname or ""):
        raise RuntimeError(f"unexpected download address: {host.hostname}")
    part, got = dest + ".part", 0
    try:
        with urllib.request.urlopen(url, timeout=60) as r, open(part, "wb") as f:
            while chunk := r.read(1 << 20):
                got += len(chunk)
                if got > size:
                    break
                f.write(chunk)
        if got != size:
            raise RuntimeError("the download was incomplete")
        with open(part, "rb") as f:
            if f.read(4) != b"\x34\x12\xaa\x55":
                raise RuntimeError("this is not a VPK file")
        os.replace(part, dest)
    finally:
        if os.path.exists(part):
            os.remove(part)


def describe(path):
    lines = []
    archive = Vpk(path)
    for mission in archive.missions():
        chapters, modes = coop_chapters(mission), mission.get("modes")
        if chapters:
            lines.append(f"co-op, {len(chapters)} chapter(s), start with:  !map {clean(chapters[0]['map'])}")
        elif isinstance(modes, dict) and modes:
            lines.append("no co-op mode (only: " + clean(", ".join(modes)) + ")")
    if not lines and archive.maps():
        return ["part of a campaign, with the maps " + clean(", ".join(archive.maps()))]
    return lines or ["no campaign inside (a mod, not a map)"]


def sync(links, addons, state_file):
    ids = list(dict.fromkeys(i for root in workshop_ids(links) for i in list_items(root)))
    if not ids:
        sys.exit("ERROR: there are no maps in that list or collection")
    try:
        with open(state_file) as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    changed = failed = 0
    for item in details(ids):
        fid = item["publishedfileid"]
        dest = os.path.join(addons, f"{PREFIX}{int(fid)}.vpk")
        if item.get("result") != 1 or not item.get("file_url") or item.get("consumer_app_id") != 550:
            print(f"SKIP  {fid}: private, removed, or not an L4D2 item")
            failed += 1
            continue
        title, size = clean(item["title"]), int(item["file_size"])
        try:
            if state.get(fid) != item["hcontent_file"] or not os.path.exists(dest):
                if shutil.disk_usage(addons).free < size + (1 << 30):
                    raise RuntimeError("not enough free disk space")
                print(f"GET   {title} ({size / 1048576:.0f} MB)", flush=True)
                download(item["file_url"], dest, size)
                state[fid] = item["hcontent_file"]
                changed += 1
            print(f"OK    {title}")
        except (OSError, RuntimeError) as e:
            print(f"FAIL  {title}: {e}")
            failed += 1
            continue
        try:
            for line in describe(dest):
                print(f"        {line}")
        except (ValueError, struct.error, AttributeError):
            print("        (could not read the map list)")
    # Remove maps that were taken out of the list or collection.
    keep = {f"{PREFIX}{int(i)}.vpk" for i in ids}
    for name in os.listdir(addons):
        if re.fullmatch(PREFIX + r"\d+\.vpk", name) and name not in keep:
            os.remove(os.path.join(addons, name))
            state.pop(name[len(PREFIX):-4], None)
            print(f"GONE  {name} is no longer in your list")
            changed += 1
    with open(state_file, "w") as f:
        json.dump(state, f)
    for c in Library(os.path.dirname(os.path.dirname(os.path.abspath(addons)))).list():
        if c["missing"]:
            print(f"PART MISSING  {c['title']} also needs {', '.join(c['missing'])}. Add the Workshop link that has them.")
    print(f"\n{len(ids)} item(s), {changed} changed, {failed} failed")
    if failed:
        sys.exit(4)
