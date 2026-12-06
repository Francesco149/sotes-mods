#!/usr/bin/env python3
"""release_mod.py — release one mod: every file of mods/<id>/ becomes an asset of the GitHub release `<id>-<version>`
(version = mod.toml's), and registry.json gets that version first in the mod's versions[] (url / sha256 / size per
file, dest mods/<id>/<file>).  A mod new to the registry gets an entry from its mod.toml.

  tools/release_mod.py ID --notes "..." [--min-loader 0.1.0] [--dry-run]

Then commit registry.json (+ the mod) and push: the launcher reads registry.json from master.
"""
import argparse, datetime, hashlib, json, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "Francesco149/sotes-mods"
SKIP = re.compile(r"(\.bak.*|~|\.pyc|\.orig)$|^__pycache__$|^\.")


def toml_field(text, key, section="mod"):
    sec = re.search(rf"^\[{section}\]\s*$(.*?)(?=^\[|\Z)", text, re.M | re.S)
    m = re.search(rf'^{key}\s*=\s*(\[.*?\]|"[^"]*")', sec.group(1) if sec else "", re.M | re.S)
    return json.loads(m.group(1)) if m else None


def dump(reg):
    """json.dumps(indent=2), lists of scalars kept on one line (the file's hand formatting)"""
    out = json.dumps(reg, indent=2, ensure_ascii=False)
    scal = r'(?:"(?:[^"\\\n]|\\.)*"|-?[\d.]+|true|false|null)'
    pat = re.compile(r"\[\n\s*(" + scal + r"(?:,\n\s*" + scal + r")*)\n\s*\]")
    return pat.sub(lambda m: "[" + ", ".join(x.strip() for x in re.split(r",\n", m.group(1))) + "]", out) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("id"); ap.add_argument("--notes", required=True)
    ap.add_argument("--min-loader", default="0.1.0"); ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    d = os.path.join(ROOT, "mods", a.id)
    toml = open(os.path.join(d, "mod.toml"), encoding="utf-8").read()
    ver = toml_field(toml, "version")
    tag = f"{a.id}-{ver}"
    files = sorted(f for f in os.listdir(d) if os.path.isfile(os.path.join(d, f)) and not SKIP.search(f))
    reg_path = os.path.join(ROOT, "registry.json")
    reg = json.load(open(reg_path, encoding="utf-8"))
    entry = next((m for m in reg["mods"] if m["id"] == a.id), None)
    if entry and any(v["version"] == ver for v in entry["versions"]):
        sys.exit(f"{a.id} {ver} is already in registry.json (bump mod.toml's version)")
    rec = {"version": ver, "released": datetime.date.today().isoformat(), "notes": a.notes,
           "min_loader": a.min_loader, "requires": {}, "files": []}
    for f in files:
        b = open(os.path.join(d, f), "rb").read()
        rec["files"].append({"kind": "download", "dest": f"mods/{a.id}/{f}",
                             "url": f"https://github.com/{REPO}/releases/download/{tag}/{f}",
                             "sha256": hashlib.sha256(b).hexdigest(), "size": len(b)})
    print(f"{tag}: {', '.join(files)}")
    if a.dry_run:
        print(json.dumps(rec, indent=1)); return
    name = toml_field(toml, "name") or a.id
    with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as nf:
        nf.write(a.notes)
    subprocess.run(["gh", "release", "create", tag, "-R", REPO, "--title", f"{name} {ver}", "--notes-file", nf.name,
                    "--latest=false"] + [os.path.join(d, f) for f in files], check=True)
    os.unlink(nf.name)
    if not entry:
        entry = {"id": a.id, "name": name, "description": toml_field(toml, "description") or "",
                 "keywords": toml_field(toml, "keywords") or [], "target_games": toml_field(toml, "target_games") or [],
                 "versions": []}
        reg["mods"].append(entry)
    entry["versions"].insert(0, rec)
    with open(reg_path, "w", encoding="utf-8") as fh:
        fh.write(dump(reg))
    print(f"released {tag}; registry.json updated (commit + push it)")


if __name__ == "__main__":
    main()
