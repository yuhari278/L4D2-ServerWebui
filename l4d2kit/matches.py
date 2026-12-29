"""Turns the files from plugins/l4d2_matchlog.sp into a recap for one month."""
import os, re

FOLDER = "left4dead2/addons/sourcemod/data/l4d2_matches"
COUNTS = ("damage", "downs", "kills", "zombies", "specials", "revives", "heals", "falls", "deaths")
PAUSE = 2 * 3600   # a longer break than this starts a new match


def months(install):
    """Months with something in them, newest first."""
    try:
        names = os.listdir(os.path.join(install, FOLDER))
    except OSError:
        return []
    return sorted((n[:-4] for n in names if re.fullmatch(r"\d{4}-\d\d\.txt", n)), reverse=True)


def read(install, month):
    """The chapters of one month, in order. Skips lines it can't understand, such as a half-written one."""
    chapters = []
    try:
        with open(os.path.join(install, FOLDER, month + ".txt"), encoding="utf-8", errors="replace") as f:
            lines = f.read().split("\n")
    except OSError:
        return chapters
    for line in lines:
        kind, *v = line.split("\t")
        try:
            if kind == "chapter":
                chapters.append({"end": int(v[0]), "map": v[1], "result": v[2], "difficulty": v[3],
                                 "seconds": int(v[4]), "people": {}, "hits": [], "stat": [], "weapon": []})
            elif kind == "player" and chapters:
                chapters[-1]["people"][v[0]] = (v[1], dict(zip(COUNTS, map(int, v[2:11]), strict=True)))
            elif kind == "hit" and chapters:
                chapters[-1]["hits"].append((v[0], v[1], int(v[2])))
            elif kind in ("stat", "weapon") and chapters and re.fullmatch(r"[a-z0-9_]+", v[1]):
                chapters[-1][kind].append((v[0], v[1], int(v[2])))
        except (IndexError, ValueError):
            continue
    return chapters


def matches(chapters, campaign_of):
    """Joins chapters of the same campaign into matches."""
    found = []
    for c in chapters:
        campaign, last = campaign_of(c["map"]), found[-1] if found else None
        if not last or last["campaign"] != campaign or last["result"] == "won" or c["end"] - c["seconds"] - last["end"] > PAUSE:
            last = {"campaign": campaign, "start": c["end"] - c["seconds"], "wipes": 0, "people": {}, "damage": {}}
            found.append(last)
        last.update(end=c["end"], map=c["map"], result=c["result"], difficulty=c["difficulty"])
        last["wipes"] += c["result"] == "lost"
        for ident, (_, counts) in c["people"].items():
            last["damage"][ident] = last["damage"].get(ident, 0) + counts["damage"]
    return found


def recap(install, month, campaign_of):
    chapters, people, pairs = read(install, month), {}, {}
    for c in chapters:
        for ident, (name, counts) in c["people"].items():
            p = people.setdefault(ident, dict.fromkeys(COUNTS, 0) | {"chapters": 0, "stat": {}, "weapon": {}})
            p["name"] = name   # the newest one
            p["chapters"] += 1
            for k in COUNTS:
                p[k] += counts[k]
        for kind in ("stat", "weapon"):
            for ident, what, amount in c[kind]:
                if ident in people:
                    people[ident][kind][what] = people[ident][kind].get(what, 0) + amount
        for attacker, victim, damage in c["hits"]:
            pairs[attacker, victim] = pairs.get((attacker, victim), 0) + damage
    for (attacker, victim), damage in sorted(pairs.items(), key=lambda x: x[1]):
        if attacker in people and victim in people:   # the biggest comes last and stays
            people[attacker]["target"] = {"name": people[victim]["name"], "damage": damage}
    listed = []
    for m in reversed(matches(chapters, campaign_of)):
        worst = max(m["damage"], key=m["damage"].get, default=None)
        listed.append({k: m[k] for k in ("campaign", "map", "start", "end", "result", "difficulty", "wipes")} | {
            "people": [people[i]["name"] for i in m["damage"]],
            "worst": {"name": people[worst]["name"], "damage": m["damage"][worst]} if worst and m["damage"][worst] else None})
    order = sorted(people.values(), key=lambda p: (-p["damage"], -p["kills"], -p["downs"], p["name"].lower()))
    return {"people": order, "matches": listed}
