#!/usr/bin/env python3
"""build_route.py — the nav mod's route data from full-playthrough scans.

Input: scan_full.py's per-leaf scans (scans3) of OpenSummoners' verified story scenarios (EN-old, rhost): one row per 4
frames (room story script lx ly leader fcount + every story flag's value).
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
    """scan_full.py's LEAF.txt + LEAF.json → rows with every story flag's value {id: v}: the counters (final value not
    0 / 1) from their packed columns, the rest = their final value for each entry the table has at that row (a 0/1
    flag only appears by being appended; the last-entry columns confirm it)"""
    meta = json.load(open(path[:-4] + ".json"))
    ids, fin, packs = meta["ids"], meta["final"], meta["packs"]
    tracked = {i for p in packs for i in p}
    nb = len(meta["base"])
    rows = []
    run = {}                                    # no final table (the leaf ends off-world): appends seen so far
    for line in open(path):
        t = line.split()
        if not t or not t[0].isdigit():
            continue
        v = [int(float(x)) for x in t]
        f, room, story, script, x, y, lid, fc, last_id, last_val = v[:10]
        if not ids:
            if fc and last_id:
                run[last_id] = last_val
            flags = dict(run)
            flags[100100101] = story
            rows.append(dict(f=f, room=room, story=story, script=script, x=x, y=y, leader=lid, fc=fc, flags=flags,
                             last=(last_id, last_val)))
            continue
        flags = {ids[i]: fin[i] for i in range(min(fc, len(ids))) if i not in tracked and fin[i]}
        for col, p in zip(v[1 + nb:], packs):
            for i in p:                         # balanced base-10000 digits
                d = (col + 5000) % 10000 - 5000
                if d and i < fc:
                    flags[ids[i]] = d
                col = (col - d) // 10000
        rows.append(dict(f=f, room=room, story=story, script=script, x=x, y=y, leader=lid, fc=fc, flags=flags,
                         last=(last_id, last_val)))
    return rows


IGNORE = {100100102}            # the time of day: not progress


def visits(rows, leaf, seen_rooms):
    """first visits that mark progress: the first room of a new area group, or a room whose cutscene starts within
    ~4 s of entering (most scripted beats).  Done in the game = the room's area state (visited) + the story value."""
    out, groups = [], {r // 1000 for r in seen_rooms}
    i, n = 0, len(rows)
    while i < n:
        r = rows[i]
        room = r["room"]
        if room and room not in seen_rooms and (i == 0 or rows[i - 1]["room"] != room):
            seen_rooms.add(room)
            j, ev = i, None
            while j < n and rows[j]["room"] == room and rows[j]["f"] - r["f"] < 240:
                if rows[j]["script"] == 1 and j > i and rows[j - 1]["script"] == 0:
                    k = j
                    while k < n and rows[k]["script"] == 1:
                        k += 1
                    if rows[min(k, n - 1)]["f"] - rows[j]["f"] > 240:      # a real scene, not a door's blink
                        ev = rows[j]
                    break
                j += 1
            new_group = room // 1000 not in groups
            groups.add(room // 1000)
            if new_group or ev:
                at = ev or r
                out.append(dict(leaf=leaf, f=r["f"], story=r["story"], story_was=r["story"], changes={}, visit=room,
                                room=room, x=at["x"], y=at["y"], trig_f=at["f"], at_room=room, in_event=bool(ev),
                                leader=r["leader"]))
        i += 1
    return out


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
        if prev and not load and r["flags"] != prev["flags"]:
            ch = {k: v for k, v in r["flags"].items() if prev["flags"].get(k) != v and k not in IGNORE}
            ch.update({k: 0 for k in prev["flags"] if k not in r["flags"] and k not in IGNORE})
            if ch:
                trig = last_free or prev
                out.append(dict(leaf=leaf, f=r["f"], story=r["story"], story_was=prev["story"], changes=ch,
                                room=trig["room"], x=trig["x"], y=trig["y"], trig_f=trig["f"], at_room=r["room"],
                                in_event=r["script"] == 1 or prev["script"] == 1, leader=r["leader"]))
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
    allm, alle, seen, seen_rooms = [], {}, set(), set()
    for leaf in order:
        p = os.path.join(src, leaf + ".txt")
        if not os.path.exists(p):
            print(f"missing {leaf}", file=sys.stderr)
            continue
        rows = parse(p)
        ms, es = milestones(rows, leaf)
        ms = sorted(ms + visits(rows, leaf, seen_rooms), key=lambda m: m["f"])
        for m in ms:
            sig = (m["story"], tuple(sorted(m["changes"].items())), m.get("visit"))
            if sig in seen:          # a leaf replays its chain's earlier legs: keep the first sighting
                continue
            seen.add(sig)
            allm.append(m)
        for a, b, walked, f, lf in es:
            e = alle.setdefault((a, b), dict(a=a, b=b, walked=0, scripted=0, first=f"{lf}@{f}"))
            e["walked" if walked else "scripted"] += 1
    json.dump(allm, open(os.path.join(dst, "milestones.json"), "w"), indent=0)
    json.dump(sorted(alle.values(), key=lambda e: (e["a"], e["b"])), open(os.path.join(dst, "edges.json"), "w"), indent=0)
    print(f"{len(allm)} milestones; {len(alle)} room transitions")


if __name__ == "__main__":
    main()
