#!/usr/bin/env python3
"""showcase.py — the SotES Mod Loader showcase video: scripted gameplay clips (video/plan.lua, captured on Windows)
+ the slow-motion high-refresh wipe from the owner's 180 fps camera recording, captions over the footage (no cards on
black), the game's own Loch Carudale theme.  Same look as the Recettear one (../recettear-mods tools/showcase).

  tools/showcase/showcase.py CLIPS_DIR CAMERA.MOV MUSIC.wav [-o OUTDIR] [--preview] [--only SEG] [--copies]

CLIPS_DIR = capture.sh's out/ (title, wide, display, wpage, wardrobe, branch, hall, navwalk, navhint, navmap, outro .mkv: 854 x 480 RGB, one
frame per game tick = 62.5 fps of game time); CAMERA.MOV = the owner's phone recording of the 144 Hz monitor (180 fps stored
as 59.94: 1/3 speed): stock 60 walking right, Frame Rate -> Auto (144) walking back, -> 240 + VSync off walking right;
MUSIC.wav = BGM 60 (Loch Carudale) from the user's own sotesp.dll (DATA 24001, WMA).  Nothing derived from the
game goes into the repo.  Output: OUTDIR/showcase_1080p60.mp4, showcase_discord.mp4 (< 20 MB),
showcase_readme.mp4 (< 10 MB, GitHub's README upload limit).
"""
import argparse, os, subprocess, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont


W, H, FPS = 1920, 1080, 60
TICK_FPS = 62.5          # the room loop's rate: one 16 ms tick per captured frame
SMOOTH = 60              # the nav segments: one tick per output frame (no dropped ticks; 0.96x game speed)
FONT = "/usr/share/fonts/TTF/Roboto-%s.ttf"
AMBER, INK, CREAM, WHITE = (255, 184, 28), (22, 17, 12), (238, 226, 205), (255, 255, 255)
XF = 0.4                 # cross-fade between segments (s)
DISCORD_MB, README_MB = 19.0, 9.5
REPO = "github.com/Francesco149/sotes-mod-loader"


def font(weight, size):
    return ImageFont.truetype(FONT % weight, size)


def spaced(d, xy, s, f, fill, track):
    """letter-spaced text; returns its width"""
    x, y = xy
    for ch in s:
        d.text((x, y), ch, font=f, fill=fill)
        x += d.textlength(ch, font=f) + track
    return x - xy[0] - track


def spaced_w(d, s, f, track):
    return sum(d.textlength(ch, font=f) + track for ch in s) - track


def plate(w, h, radius=20, alpha=205, accent=True, pad=40):
    """a dark rounded plate with a soft shadow (+ an amber bar on its left edge); returns (image, origin of the plate)"""
    img = Image.new("RGBA", (w + 2 * pad, h + 2 * pad), (0, 0, 0, 0))
    sh = Image.new("L", img.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle((pad, pad + 8, pad + w, pad + h + 8), radius, fill=150)
    img.putalpha(sh.filter(ImageFilter.GaussianBlur(16)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((pad, pad, pad + w, pad + h), radius, fill=INK + (alpha,))
    if accent:
        d.rounded_rectangle((pad, pad, pad + 10, pad + h), 5, fill=AMBER + (255,))
    return img, pad


def chip(kicker, title, sub=None, title_size=50):
    """feature caption: amber kicker, bold title, one or two lines of detail"""
    fk, ft, fs = font("Bold", 21), font("Black", title_size), font("Medium", 27)
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    subs = sub.split("\n") if sub else []
    tw = max([spaced_w(probe, kicker.upper(), fk, 3), probe.textlength(title, font=ft)] +
             [probe.textlength(s, font=fs) for s in subs])
    w = int(tw) + 38 + 34
    h = 24 + 26 + 8 + int(title_size * 1.16) + (10 + 36 * len(subs) if subs else 0) + 22
    img, pad = plate(w, h)
    d = ImageDraw.Draw(img)
    x, y = pad + 38, pad + 24
    spaced(d, (x, y), kicker.upper(), fk, AMBER + (255,), 3)
    y += 26 + 8
    d.text((x, y - 6), title, font=ft, fill=WHITE + (255,))
    y += int(title_size * 1.16) + 10
    for s in subs:
        d.text((x, y - 4), s, font=fs, fill=CREAM + (255,))
        y += 36
    return img, pad, w, h


def pill(text, size=30, fill=AMBER, ink=INK):
    f = font("Bold", size)
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    w, h = int(probe.textlength(text, font=f)) + 44, int(size * 1.9)
    pad = 24
    img = Image.new("RGBA", (w + 2 * pad, h + 2 * pad), (0, 0, 0, 0))
    sh = Image.new("L", img.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle((pad, pad + 5, pad + w, pad + h + 5), h // 2, fill=140)
    img.putalpha(sh.filter(ImageFilter.GaussianBlur(9)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((pad, pad, pad + w, pad + h), h // 2, fill=fill + (245,))
    d.text((pad + 22, pad + h / 2), text, font=f, fill=ink + (255,), anchor="lm")
    return img, pad, w, h


def note(text, size=24):
    """small caption on a faint plate"""
    f = font("Medium", size)
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    w, h = int(probe.textlength(text, font=f)) + 36, int(size * 1.9)
    img, pad = plate(w, h, radius=h // 2, alpha=170, accent=False, pad=20)
    ImageDraw.Draw(img).text((pad + 18, pad + h / 2), text, font=f, fill=CREAM + (255,), anchor="lm")
    return img, pad, w, h


def headline(lines, sub, align="left"):
    """the opening / end plate: big two-weight title, amber rule, detail lines"""
    fb, fs = font("Black", 84), font("Medium", 30)
    probe = ImageDraw.Draw(Image.new("RGBA", (8, 8)))
    subs = sub.split("\n")
    tw = int(max([probe.textlength(s, font=fb) for s in lines] + [probe.textlength(s, font=fs) for s in subs]))
    w = tw + 2 * 48
    h = 40 + 92 * len(lines) + 30 + 40 * len(subs) + 34
    img, pad = plate(w, h, radius=26, alpha=215, accent=False)
    d = ImageDraw.Draw(img)

    def tx(s, f):
        return pad + (48 if align == "left" else (w - probe.textlength(s, font=f)) / 2)
    y = pad + 34
    for i, s in enumerate(lines):
        d.text((tx(s, fb), y), s, font=fb, fill=(AMBER if i == len(lines) - 1 and len(lines) > 1 else WHITE) + (255,))
        y += 92
    y += 10
    rx = pad + 48 if align == "left" else pad + w / 2 - 60
    d.rounded_rectangle((rx, y, rx + 120, y + 6), 3, fill=AMBER + (255,))
    y += 24
    for s in subs:
        d.text((tx(s, fs), y), s, font=fs, fill=CREAM + (255,))
        y += 40
    return img, pad, w, h


def place(card, anchor, mx=56, my=52, y=None):
    """top-left of the card image for an anchor: tr tl bl br bc c (+ explicit y)"""
    img, pad, w, h = card
    x = {"l": mx, "r": W - mx - w, "c": (W - w) // 2}[anchor[1] if len(anchor) > 1 else "c"]
    yy = {"t": my, "b": H - my - h, "c": (H - h) // 2}[anchor[0]]
    if y is not None:
        yy = y
    return x - pad, yy - pad


class Seg:
    """one segment: a clip (or a filter graph producing [v]) + overlays"""
    def __init__(self, name, dur):
        self.name, self.dur, self.ov, self.pre = name, dur, [], None

    def add(self, card, anchor, t0, t1=None, slide=44, **kw):
        t1 = self.dur - 0.25 if t1 is None else t1
        self.ov.append((card[0], place(card, anchor, **kw), t0, t1, slide if "r" in anchor else -slide if "l" in anchor else 0))
        return self


def render_seg(seg, inputs, graph, out, tmp, preview):
    """graph must end in [v] (W×H, FPS); overlays are faded + slid in on top"""
    cmd = ["ffmpeg", "-v", "error", "-y"] + inputs
    n = sum(1 for a in inputs if a == "-i")
    g, cur = graph, "v"
    for k, (img, (x, y), t0, t1, slide) in enumerate(seg.ov):
        p = os.path.join(tmp, f"{seg.name}_{k}.png")
        img.save(p)
        d = t1 - t0
        cmd += ["-loop", "1", "-framerate", str(FPS), "-t", f"{d:.3f}", "-i", p]
        g += (f";[{n + k}:v]format=rgba,fade=t=in:st=0:d=0.35:alpha=1,fade=t=out:st={d - 0.3:.3f}:d=0.3:alpha=1,"
              f"setpts=PTS+{t0:.3f}/TB[o{k}]")
        xe = f"{x}+{slide}*pow(1-min(1\\,(t-{t0:.3f})/0.45)\\,3)" if slide else str(x)
        g += f";[{cur}][o{k}]overlay=x='{xe}':y={y}:eof_action=pass:enable='between(t,{t0:.3f},{t1:.3f})'[w{k}]"
        cur = f"w{k}"
    g += f";[{cur}]format=yuv420p[out]"
    cmd += ["-filter_complex", g, "-map", "[out]", "-t", f"{seg.dur:.3f}", "-r", str(FPS), "-c:v", "libx264",
            "-preset", "veryfast" if preview else "fast", "-crf", "20" if preview else "10", "-pix_fmt", "yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-an", out]
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    if r.returncode:
        sys.exit(f"{seg.name}: {r.stderr[-3000:]}")


def game(start, dur, extra="", rate=TICK_FPS):
    """a captured clip → [v]: RGB → BT.709"""
    # the game's 854 x 480 view: nearest x4 (3416 x 1920), then area down to 1920 x 1080 = sharp pixels of even width
    # the clips hold one frame per game tick (16 ms).  rate 62.5 = the game's own speed, resampled to 60 (one tick in 25
    # dropped: a hitch every 0.4 s); rate 60 (SMOOTH) = every tick its own frame, the game at 0.96x speed
    return (f"[0:v]setpts=N/{rate}/TB,trim=start={start}:duration={dur + 0.1},setpts=PTS-STARTPTS,fps={FPS},"
            f"scale=iw*4:ih*4:flags=neighbor,scale={W}:{H}:flags=area:out_color_matrix=bt709:out_range=tv{extra},"
            f"format=yuv444p[v]")


# the camera recording (PLIB2514.MOV): file time = 1/3 real time.  The routine is one walk out and back: stock 60
# walks right and stops, Auto 144 walks back from that very spot and stops, 240 / VSync off walks right again — so the
# wipes run in the pauses on matching pictures (aligned by 96 x 54 thumbnails: stock 12.0 = 144 42.97, 144 49.9 =
# 240 90.5).  Each pane: (label, file start, file length); the wipe takes WIPE s from the next pane's own pause.
CAM_FPS_FILE = "60000/1001"
CAM = (("Stock  ·  60 fps", 8.8, 3.6), ("Auto  ·  144 Hz", 42.3, 7.3), ("240 fps  ·  VSync off", 89.4, 5.0))
CAM_WIPE = 0.75
GRADE = "colorlevels=rimax=0.80:gimax=0.80:bimax=0.80,eq=gamma=1.10:saturation=1.06"   # the phone underexposes
WIPE_EXPR = "if(lt(abs(X-W*P),4),255,if(lt(X,W*P),A,B))"    # B in from the right behind an 8 px white bar


def cam_graph():
    g, cur, t = "", "p0", CAM[0][2]
    for k, (_, start, length) in enumerate(CAM):
        g += (f"[0:v]trim=start={start}:duration={length + (CAM_WIPE if k < len(CAM) - 1 else 0)},setpts=PTS-STARTPTS,"
              f"fps={CAM_FPS_FILE},{GRADE},format=gbrp[p{k}];")
    for k in range(1, len(CAM)):
        g += f"[{cur}][p{k}]xfade=transition=custom:duration={CAM_WIPE}:offset={t}:expr='{WIPE_EXPR}'[x{k}];"
        cur, t = f"x{k}", t + CAM[k][2]
    g += f"[{cur}]setpts=N/{FPS}/TB,fps={FPS},format=yuv444p[v]"
    return g, sum(c[2] for c in CAM) * 60000 / 1001 / FPS


# the Steam Deck (owner's phone recording of the Deck in Game Mode, 1080p60, 2026-12-06 evening, IMG_0165.MOV — loader
# e167c29, the round-3 smoothness build): five cuts, short dissolves.  (file start, length, pill).  MangoHud: the fight
# 59-61 fps at 7.6-7.7 W battery draw; the map reads 50-52 for ~2 s after it opens, then 59-60.
DECK = ((0.0, 2.8, "in your Steam library  ·  Game Mode"),
        (3.8, 4.4, "its launcher: play, mods, settings  ·  on the pad"),
        (22.1, 2.7, "straight into the game  ·  no setup dialog"),
        (31.2, 4.0, "M / L3  ·  the Navigator's world map"),          # the map is up 31.6–35.2
        (41.3, 6.0, "a real fight  ·  60 fps, ~7.7 W"))
DECK_XF = 0.3


def deck_graph():
    g, cur, t = "", "d0", DECK[0][1]
    for k, (start, length, _) in enumerate(DECK):
        g += (f"[0:v]trim=start={start}:duration={length + DECK_XF},setpts=PTS-STARTPTS,fps={FPS},"
              f"scale={W}:{H}:flags=lanczos,format=yuv444p[d{k}];")
    starts = [0.0]
    for k in range(1, len(DECK)):
        g += f"[{cur}][d{k}]xfade=transition=fade:duration={DECK_XF}:offset={t - DECK_XF:.3f}[y{k}];"
        starts.append(t - DECK_XF)
        cur, t = f"y{k}", t - DECK_XF + DECK[k][1]
    g += f"[{cur}]null[v]"
    return g, t, starts


def build(clips, mov, a):
    """[(Seg, ffmpeg inputs, graph)]"""
    def clip(n):
        return ["-i", os.path.join(clips, n + ".mkv")]
    segs = []

    # 1 — boot: the opening ends on the title; the loader's badge + the filled side bars
    s = Seg("01_title", a.title_len)
    s.add(headline(["Fortune Summoners", "Mod Loader"], "quality-of-life + new content\nfor the Steam release (Special Edition)"),
          "cl", 0.35, a.title_len - 2.6, y=300)
    segs.append((s, clip("title"), game(a.title_start, s.dur)))

    # 2 — widescreen, live
    s = Seg("02_wide", a.wide_len)
    s.add(chip("mod · display", "Widescreen", "a wider view of every room,\nthe HUD at the screen's edges"), "tr", 0.4, my=150)
    s.add(pill("4:3  ·  the game as shipped", fill=CREAM), "bc", 0.4, a.wide_switch, my=40)
    s.add(pill("16:9  ·  switched live"), "bc", a.wide_switch, my=40)
    segs.append((s, clip("wide"), game(a.wide_start, s.dur)))

    # 3 — Display Settings in the game's own Options
    s = Seg("03_display", a.display_len)
    s.add(chip("mod · display", "Display Settings", "a page in the game's own Options:\nwindow, scaling, aspect, HUD, frame rate"), "bl", 0.8, my=250)
    segs.append((s, clip("display"), game(a.display_start, s.dur)))

    # 4 — the first swap + 240 / VSync off in slow motion, three-way wipe
    g, dur = cam_graph()
    s = Seg("04_hirefresh", dur - 0.05)
    s.add(chip("mod · display", "High refresh rate", "frames interpolated up to your display's rate;\nthe game's speed is unchanged"), "tl", 0.4, y=150)
    t = 0.0
    for k, (lab, _, length) in enumerate(CAM):
        on = length * 60000 / 1001 / FPS
        s.add(pill(lab, fill=CREAM if k == 0 else AMBER), "tr", max(0.4, t), min(s.dur - 0.25, t + on), slide=0)
        t += on
    s.add(note("slow motion, 1/3 speed  ·  180 fps camera on a 144 Hz monitor"), "tr", 0.6, y=52 + 57 + 18)
    segs.append((s, ["-i", mov], g))

    # 5 — the Wardrobe page: the Preset list, the preview following the highlighted look
    s = Seg("05_wpage", a.wpage_len)
    s.add(chip("mod · wardrobe", "Wardrobe", "Arche, Sana and Stella by region:\npresets or your own colours, live preview"), "bl", 0.4, my=250)
    segs.append((s, clip("wpage"), game(a.wpage_start, s.dur)))

    # 6 — the looks in the field, a 2x inset on Arche
    s = Seg("06_wardrobe", a.wardrobe_len)
    cx, cy = a.arche
    ins = (f",split[m][c];[c]crop=240:270:{cx - 120}:{cy - 150},scale=480:540:flags=neighbor,"
           f"pad=492:552:6:6:color=0xffb81c[i];[m][i]overlay=1372:300")
    s.add(chip("mod · wardrobe", "Every sprite of hers", "recoloured from your own game files as they load;\nthe artwork's shading is kept"), "tr", 0.4, my=40)
    for k, lab in enumerate(["Original", "Midnight", "Ocean", "Sakura", "Forest"]):
        t0 = max(0.4, (k * 84 + 1) / 60)
        s.add(pill(lab, size=28, fill=CREAM if k == 0 else AMBER), "tr", t0, min(s.dur - 0.25, ((k + 1) * 84 + 1) / 60),
              slide=0, mx=W - 1372 - 492 + 150, y=300 + 552 + 14)
    segs.append((s, clip("wardrobe"), game(a.wardrobe_start, s.dur, ins)))

    # 7 — the Recettear crossover: the branch shop behind Arche's house
    s = Seg("07_branch", a.branch_len)
    s.add(chip("mod · recettear", "A crossover: Tonkiness Branch", "Recette and Tear open a shop in the storeroom:\nstock, customers, haggling, the loan"), "tr", 0.4, my=150)
    segs.append((s, clip("branch"), game(a.branch_start, s.dur)))

    # 8 — the Hall of Trials
    s = Seg("08_hall", a.hall_len)
    s.add(chip("mod · recettear", "The Hall of Trials", "Recettear's first dungeon as side-scrolling floors,\na new maze every visit, its monsters and treasure"), "bl", 0.4, my=40)
    segs.append((s, clip("hall"), game(a.hall_start, s.dur)))

    # 9-11 — the Navigator: the area to go to next, more help only on request, the painted world map (owner's saves:
    # Day 8 on the road east of the school / Day 8 in the Korat Caves / Day 10 in Mayberk Manor)
    # (smooth: one tick per 60 fps frame, so a tick lasts 1/60 s here)
    TK = 1 / SMOOTH
    h1 = 150 * TK                                   # the plans press H / M at these ticks (video/nav*.lua)
    s = Seg("09_navwalk", a.navwalk_len)
    s.add(chip("mod · nav", "Navigator", "where the story goes next, from full verified\nplaythroughs: the area first, more if you ask"), "tl", 0.4, y=150)
    s.add(pill("default  ·  just the area", fill=CREAM), "bc", 0.4, h1 + 0.1, my=40)
    s.add(pill("H  ·  what to do, and the way"), "bc", h1 + 0.1, my=40)
    segs.append((s, clip("navwalk"), game(a.navwalk_start, s.dur, rate=SMOOTH)))

    h2 = (150 + 150 + 60 + 40) * TK                 # nav2.lua: level 1 for 150 ticks + 6 steps + 40
    s = Seg("10_navhint", a.navhint_len)
    s.add(chip("mod · nav", "Hints on request", "no spoilers by default: puzzle solutions\nonly when you press H again"), "bl", 0.4, my=250)
    s.add(pill("default  ·  just the area", fill=CREAM), "bc", 0.4, h1 + 0.1, my=40)
    s.add(pill("H  ·  the goal"), "bc", h1 + 0.1, h2 + 0.1, my=40)
    s.add(pill("H again  ·  the solution"), "bc", h2 + 0.1, min(s.dur - 0.25, h2 + 220 * TK), my=40)
    segs.append((s, clip("navhint"), game(a.navhint_start, s.dur, rate=SMOOTH)))

    s = Seg("11_navmap", a.navmap_len)
    s.add(chip("mod · nav", "World map", "hand-painted; laid out from the game's own doors,\nthe route to the next place in gold"), "bl", 0.4, 3.4, my=150)
    s.add(pill("M  ·  the world map"), "bc", 80 * TK + 0.1, min(s.dur - 0.25, 340 * TK), my=40)
    segs.append((s, clip("navmap"), game(a.navmap_start, s.dur, rate=SMOOTH)))

    # 12 — the Steam Deck (phone footage of Game Mode): skipped without --deck
    if a.deck:
        g, dur, starts = deck_graph()
        s = Seg("13_deck", dur)
        s.add(chip("steam deck · proton", "Steam Deck", "a Game Mode launcher sets it all up;\nthe music fixed, mods on / off on the pad"),
              "bl", 0.4, starts[2], my=40)
        for k, (_, length, lab) in enumerate(DECK):
            t0, t1 = starts[k] + (0.4 if k == 0 else DECK_XF), min(dur - 0.25, starts[k] + length)
            s.add(pill(lab), "tc", t0, t1, slide=0, my=20)
        segs.append((s, ["-i", a.deck], g))

    # 13 — end plate over the street
    s = Seg("12_outro", 8.0)
    s.add(headline(["SotES Mod Loader"], f"{REPO}\nfree + open source (MIT)  ·  you need your own copy of the game", "center"), "cc", 0.8, 7.9)
    dim = ",eq=brightness=-0.10:saturation=0.85,gblur=sigma=3:enable='gte(t,0.6)'"
    segs.append((s, clip("outro"), game(a.outro_start, s.dur, dim)))
    return segs


def assemble(parts, durs, music, out, preview):
    """cross-fade the segments, lay the looped music under them"""
    cmd = ["ffmpeg", "-v", "error", "-y"]
    for p in parts:
        cmd += ["-i", p]
    cmd += ["-stream_loop", "-1", "-i", music]
    g, cur, t = "", "0:v", durs[0]
    for k in range(1, len(parts)):
        g += f"[{cur}][{k}:v]xfade=transition=fade:duration={XF}:offset={t - XF:.3f}[x{k}];"
        cur, t = f"x{k}", t + durs[k] - XF
    g += f"[{cur}]fade=t=in:st=0:d=0.5,fade=t=out:st={t - 0.6:.3f}:d=0.6,format=yuv420p[v];"
    g += f"[{len(parts)}:a]atrim=0:{t:.3f},volume=-4dB,afade=t=in:st=0:d=0.4,afade=t=out:st={t - 3:.3f}:d=3[a]"
    cmd += ["-filter_complex", g, "-map", "[v]", "-map", "[a]", "-t", f"{t:.3f}", "-r", str(FPS), "-c:v", "libx264",
            "-preset", "veryfast" if preview else "slow", "-crf", "22" if preview else "15", "-pix_fmt", "yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:a", "aac", "-b:a", "320k", "-movflags", "+faststart", out]
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    if r.returncode:
        sys.exit(r.stderr[-3000:])
    return t


def small(final, out, dur, mb, height=720, fps=60, akb=128):
    """a 2-pass copy under `mb` MB"""
    kbps = int(mb * 8192 / dur * 0.97) - akb
    log = out + ".2pass"
    base = ["ffmpeg", "-v", "error", "-y", "-i", final, "-vf", f"fps={fps},scale=-2:{height}:flags=lanczos", "-c:v", "libx264",
            "-preset", "slower", "-b:v", f"{kbps}k", "-pix_fmt", "yuv420p", "-colorspace", "bt709", "-color_primaries",
            "bt709", "-color_trc", "bt709", "-passlogfile", log]
    for extra in (["-pass", "1", "-an", "-f", "mp4", os.devnull],
                  ["-pass", "2", "-c:a", "aac", "-b:a", f"{akb}k", "-movflags", "+faststart", out]):
        r = subprocess.run(base + extra, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if r.returncode:
            sys.exit(r.stderr[-3000:])
    for f in os.listdir(os.path.dirname(out)):
        if f.startswith(os.path.basename(log)):
            os.remove(os.path.join(os.path.dirname(out), f))
    print(out, f"{os.path.getsize(out) / 1048576:.1f} MB at {kbps} kb/s video, {height}p{fps}")


def copies(final, outdir, dur):
    """the two small copies: Discord (under 20 MB) and the GitHub README (its upload limit is 10 MB)"""
    small(final, os.path.join(outdir, "showcase_discord.mp4"), dur, DISCORD_MB)
    small(final, os.path.join(outdir, "showcase_readme.mp4"), dur, README_MB, akb=96)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clips"); ap.add_argument("mov"); ap.add_argument("music")
    ap.add_argument("-o", "--outdir", default=os.path.expanduser("~/Videos/showcase/sotes"))
    ap.add_argument("--preview", action="store_true", help="fast encodes")
    ap.add_argument("--only", help="render one segment (name prefix) and stop")
    ap.add_argument("--copies", action="store_true", help="only re-encode the small copies from the existing master")
    ap.add_argument("--beat", nargs=2, metavar=("PREFIXES", "NAME"),
                    help="also cut a stand-alone video of these segments (comma-separated name prefixes, e.g. "
                         "09_,10_,11_) with the music: OUTDIR/NAME_1080p60.mp4 + its Discord / README copies")
    ap.add_argument("--render", help="comma-separated segment name prefixes to render; the other segments reuse their "
                    "existing parts in OUTDIR/parts_showcase (when the raw clips of an earlier capture are gone)")
    # cut points that depend on the capture (seconds into the clip)
    # (the 2026-11-29 capture, loader 098fb97 — wide view centres the leader; one frame per tick: owner's box, slot 8; 16:9 on at clip frame 141; same frame counts as 2026-11-28)
    for name, st, ln in (("title", 16.0, 7.5), ("wide", 0.3, 6.8), ("display", 0.3, 5.8), ("wpage", 0.5, 10.0),
                         ("wardrobe", 0.0, 6.7), ("branch", 0.5, 7.6), ("hall", 3.0, 8.5), ("outro", 0.0, 7.1),
                         ("navwalk", 0.0, 12.0), ("navhint", 0.0, 11.2), ("navmap", 0.0, 6.1)):   # nav*: Windows capture 2026-12-06 (one tick per 60 fps frame)
        ap.add_argument(f"--{name}-start", type=float, default=st)
        ap.add_argument(f"--{name}-len", type=float, default=ln)
    ap.add_argument("--wide-switch", type=float, default=1.95, help="when 16:9 comes on in the wide clip (s, after the start)")
    ap.add_argument("--deck", help="the Steam Deck phone recording (IMG_0165.MOV, 2026-12-06): adds the Deck segment before the end plate")
    ap.add_argument("--arche", type=int, nargs=2, default=(969, 694), help="Arche's feet-ish centre in the wardrobe clip (1080p; the leader-centred wide camera, loader 098fb97)")
    a = ap.parse_args()
    if a.copies:
        final = os.path.join(a.outdir, "showcase_1080p60.mp4")
        dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", final],
                                   capture_output=True, text=True).stdout)
        return copies(final, a.outdir, dur)
    tmp = os.path.join(a.outdir, "parts_showcase" + ("_preview" if a.preview else ""))
    os.makedirs(tmp, exist_ok=True)
    parts, durs = [], []
    for seg, inputs, graph in build(a.clips, a.mov, a):
        out = os.path.join(tmp, seg.name + ".mp4")
        keep = a.render and not any(seg.name.startswith(r) for r in a.render.split(","))
        if keep and not os.path.exists(out):
            sys.exit(f"{seg.name}: no part to reuse ({out})")
        if keep or (a.only and not seg.name.startswith(a.only)):
            d = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", out],
                               capture_output=True, text=True).stdout if os.path.exists(out) else ""
            parts.append(out); durs.append(float(d or seg.dur))
            continue
        print(" ", seg.name, flush=True)
        render_seg(seg, inputs, graph, out, tmp, a.preview)
        parts.append(out)
        durs.append(float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", out],
                                         capture_output=True, text=True).stdout or seg.dur))
    if a.only:
        return
    final = os.path.join(a.outdir, "showcase_1080p60" + ("_preview" if a.preview else "") + ".mp4")
    dur = assemble(parts, durs, a.music, final, a.preview)
    print(final, f"{dur:.1f} s  {os.path.getsize(final) / 1048576:.1f} MB")
    if not a.preview:
        copies(final, a.outdir, dur)
    if a.beat:
        pre, name = a.beat[0].split(","), a.beat[1]
        sel = [(p, d) for p, d in zip(parts, durs) if any(os.path.basename(p).startswith(x) for x in pre)]
        bfinal = os.path.join(a.outdir, name + "_1080p60" + ("_preview" if a.preview else "") + ".mp4")
        bdur = assemble([p for p, _ in sel], [d for _, d in sel], a.music, bfinal, a.preview)
        print(bfinal, f"{bdur:.1f} s  {os.path.getsize(bfinal) / 1048576:.1f} MB")
        if not a.preview:
            small(bfinal, os.path.join(a.outdir, name + "_discord.mp4"), bdur, DISCORD_MB)
            small(bfinal, os.path.join(a.outdir, name + "_readme.mp4"), bdur, README_MB, akb=96)


if __name__ == "__main__":
    main()
