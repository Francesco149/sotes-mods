#!/usr/bin/env python3
"""scan_full.py LEAF — one story leaf of OpenSummoners' verified playthrough → route samples for build_route.py.

rd new (replay the leaf) → read the final story-flag table (ids by entry: the table only appends, so an entry keeps
its id) → rd scan every 4 frames: room story script lx ly lid fcount + the LAST entry's id / value (a flag set to 1
for the first time = an append: these catch it) + every entry whose final value is not 0 / 1 (the counters), packed 2
to a column as balanced base-10000 digits (rd prints 9 significant digits; its server samples ≤ 32 programs a run).
Writes SCANS/LEAF.txt + SCANS/LEAF.json (ids, final values, packing; reused when present).  EN-old, rhost."""
import json, os, re, subprocess, sys

OSS = "/opt/src/OpenSummoners"
OUT = os.environ.get("NAV_SCANS", "/mnt/ephemeral/opensummoners/nav/scans3")
OLD = "/mnt/ephemeral/opensummoners/nav/scans2"   # final tables read by an earlier pass
N = 120


def rd(*a, timeout=None):
    p = subprocess.run(["nix", "develop", "--command", "./rd", *a], cwd=OSS, capture_output=True, text=True, timeout=timeout)
    return p.returncode, p.stdout + p.stderr


def main():
    leaf = sys.argv[1]
    run = "nav2-" + leaf
    os.makedirs(OUT, exist_ok=True)
    txt, meta_p = os.path.join(OUT, leaf + ".txt"), os.path.join(OUT, leaf + ".json")
    if os.path.exists(txt) and os.path.exists(meta_p):
        return print(f"have {leaf}")
    meta = None
    for d in (OUT, OLD):
        mp = os.path.join(d, leaf + ".json")
        if os.path.exists(mp):
            meta = json.load(open(mp))
            break
    have = os.path.exists(os.path.join("/mnt/ephemeral/opensummoners/drive/runs", run, "movie.jsonl"))
    if not (meta and have):
        rc, out = rd("new", run, "--from", leaf, "--force")
        if rc:
            return print(f"FAIL new {leaf}: {out[-400:]}")
    if not meta:
        exprs = ["s32(flags+0x1800)"] + [f"s32(flags+{12 * i})" for i in range(N)] + [f"s32(flags+{12 * i + 4})" for i in range(N)]
        rc, out = rd("eval", run, *exprs)
        vals = [int(m) for m in re.findall(r"= (-?\d+)", out)]
        if rc or len(vals) != 1 + 2 * N:
            return print(f"FAIL eval {leaf}: {out[-400:]}")
        fc = vals[0]
        meta = dict(leaf=leaf, fc=fc, ids=vals[1:1 + N][:fc], final=vals[1 + N:][:fc])
        rd("stop", run)
    fin = meta["final"]
    track = [i for i, v in enumerate(fin) if v not in (0, 1)]
    packs = [track[k:k + 2] for k in range(0, len(track), 2)]
    base = ["room", "story", "script", "lx", "ly", "lid", "s32(flags+0x1800)",
            "s32(flags+12*(s32(flags+0x1800)-1))", "s32(flags+12*(s32(flags+0x1800)-1)+4)"]
    if len(base) + len(packs) > 32:
        print(f"WARN {leaf}: {len(track)} counters, tracking the first {2 * (32 - len(base))}")
        packs = packs[:32 - len(base)]
    cols = base + ["+".join((f"{10000 ** j}*" if j else "") + f"s32(flags+{12 * i + 4})" for j, i in enumerate(p)) for p in packs]
    split = int(os.environ.get("NAV_SPLIT", "1"))
    if split > 1:                       # long leaves: frame ranges sampled side by side (each replays to its start)
        total = json.load(open(os.path.join("/mnt/ephemeral/opensummoners/drive/runs", run, "meta.json"))).get("frame") or 0
        if not total:
            mv = open(os.path.join("/mnt/ephemeral/opensummoners/drive/runs", run, "movie.jsonl")).read()
            total = max(int(x) for x in re.findall(r'"frame":\s*(\d+)', mv) or ["0"])
        from concurrent.futures import ThreadPoolExecutor
        cuts = [1 + (total - 1) * k // split for k in range(split)] + [total]
        cuts = [c - (c - 1) % 4 for c in cuts[:-1]] + [total]
        def part(k):                    # each part cached in its own file: a failed part is retried alone
            pp = os.path.join(OUT, f"{leaf}.part{k}of{split}")
            if os.path.exists(pp):
                return 0, open(pp).read()
            rc, out = rd("scan", run, "--from", str(cuts[k]), "--to", str(cuts[k + 1] - 1 if k < split - 1 else total),
                         "--watch", ",".join(cols), "--every", "4", "--fresh")
            ls = [l for l in out.splitlines() if l.startswith("scan ") or re.match(r"\s+\d+ ", l)]
            if not rc and ls and ls[0].startswith("scan "):
                open(pp, "w").write(out)
            return rc, out
        only = os.environ.get("NAV_PARTS")      # e.g. "5,4": just these parts (another host shares the leaf; needs
        #   SCANS/LEAF.json already — without it this process runs `rd new --force` and wipes the shared run)
        if only:
            for k in map(int, only.split(",")):
                rc, out = part(k)
                print(f"part {k}: {'ok' if not rc else 'FAIL ' + out[-300:]}")
            return
        with ThreadPoolExecutor(int(os.environ.get("NAV_PAR", "2"))) as ex:
            res = list(ex.map(part, range(split)))
        lines = []
        for k, (rc, out) in enumerate(res):
            ls = [l for l in out.splitlines() if l.startswith("scan ") or re.match(r"\s+\d+ ", l)]
            if rc or not ls or not ls[0].startswith("scan "):
                return print(f"FAIL scan {leaf} part {k}: {out[-600:]}")
            lines += ls if k == 0 else ls[1:]
    else:
        rc, out = rd("scan", run, "--from", "1", "--watch", ",".join(cols), "--every", "4", "--fresh")
        lines = [l for l in out.splitlines() if l.startswith("scan ") or re.match(r"\s+\d+ ", l)]
        if rc or not lines or not lines[0].startswith("scan "):
            return print(f"FAIL scan {leaf}: {out[-600:]}")
    open(txt + ".tmp", "w").write("\n".join(lines) + "\n")
    os.replace(txt + ".tmp", txt)
    meta.update(packs=packs, base=base, scheme=3)
    json.dump(meta, open(meta_p, "w"))
    print(f"done {leaf}: {len(lines) - 1} rows, {len(packs)} packs, fc {meta['fc']}")


if __name__ == "__main__":
    main()
