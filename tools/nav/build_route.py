#!/usr/bin/env python3
"""build_route.py — the nav mod's route data from full-playthrough scans.

Input: `rd scan` dumps of OpenSummoners' verified story scenarios (EN-old, rhost), one per leaf, columns
room story script lx ly fcount lastid lastval [party lid], one row per 4 frames (scan_one.sh in this dir).
Output: milestones.json (every story-flag change with where it was triggered: review / curation input) and the
walked-door edge list.  Facts only (room ids, coordinates, flag ids) — nothing of the game's data.

    build_route.py SCAN_DIR OUT_DIR [--order leaf,leaf,...]
"""
import json, os, sys

ORDER = ("rh-early-game rh-early-game-2 rh-early-game-3 rh-after-prologue rh-water-shrine story-day6-barness "
         "story-barness-hills story-barness-caves story-day7c story-day7d story-day7f story-day8d story-day11g "
         "story-day11h story-day11k story-day11l story-day11n story-day11o story-postgame-b").split()
STORY = 100100101


def parse(path):
    rows, cols = [], None
    for line in open(path):
        t = line.split()
        if not t:
            continue
        if t[0] == "frame":
            cols = len(t)
            continue
        if cols is None or not t[0].lstrip("-").isdigit():
            continue
        try:
            v = [int(x) for x in t[:11]]
        except ValueError:
            continue
        while len(v) < 11:
            v.append(0)
        rows.append(dict(f=v[0], room=v[1], story=v[2], script=v[3], x=v[4], y=v[5], fc=v[6], lid=v[7], lval=v[8],
                         party=v[9], leader=v[10]))
    return rows


def milestones(rows, leaf):
    out, edges = [], []
    prev = None
    last_free = None            # the last free-roam row (script 0, in a room)
    for r in rows:
        if r["room"] == 0:
            prev = None
            continue
        if prev and r["room"] != prev["room"] and prev["room"]:
            walked = last_free is not None and last_free["room"] == prev["room"]
            edges.append((prev["room"], r["room"], walked, r["f"], leaf))
        load = prev and (prev["fc"] == 0 or abs(r["fc"] - prev["fc"]) > 3)      # a save loaded: the whole table at once
        if prev and not load and (r["story"], r["fc"], r["lid"], r["lval"]) != (prev["story"], prev["fc"], prev["lid"], prev["lval"]):
            trig = last_free or prev
            kind = "story" if r["story"] != prev["story"] else ("new" if r["fc"] > prev["fc"] else "set")
            out.append(dict(leaf=leaf, f=r["f"], kind=kind, story=r["story"], story_was=prev["story"],
                            flag=r["lid"], val=r["lval"], fc=r["fc"],
                            room=trig["room"], x=trig["x"], y=trig["y"], at_room=r["room"],
                            in_event=r["script"] == 1 or prev["script"] == 1, party=r["party"], leader=r["leader"]))
        if r["script"] == 0:
            last_free = r
        prev = r
    return out, edges


def main():
    src, dst = sys.argv[1], sys.argv[2]
    order = ORDER
    if "--order" in sys.argv:
        order = sys.argv[sys.argv.index("--order") + 1].split(",")
    os.makedirs(dst, exist_ok=True)
    allm, alle, seen = [], {}, set()
    for leaf in order:
        p = os.path.join(src, leaf + ".txt")
        if not os.path.exists(p):
            print(f"missing {leaf}", file=sys.stderr)
            continue
        ms, es = milestones(parse(p), leaf)
        for m in ms:
            sig = (m["story"], m["flag"], m["val"], m["fc"])
            if sig in seen:          # a leaf replays its chain's earlier legs: keep the first sighting
                continue
            seen.add(sig)
            allm.append(m)
        for a, b, walked, f, lf in es:
            e = alle.setdefault((a, b), dict(a=a, b=b, walked=0, scripted=0, first=f"{lf}@{f}"))
            e["walked" if walked else "scripted"] += 1
    json.dump(allm, open(os.path.join(dst, "milestones.json"), "w"), indent=0)
    json.dump(sorted(alle.values(), key=lambda e: (e["a"], e["b"])), open(os.path.join(dst, "edges.json"), "w"), indent=0)
    ks = {}
    for m in allm:
        ks[m["kind"]] = ks.get(m["kind"], 0) + 1
    print(f"{len(allm)} milestones {ks}; {len(alle)} room transitions")


if __name__ == "__main__":
    main()
