#!/usr/bin/env python3
"""gen_tiles.py — which map tiles are solid: the TILES table of mods/nav/rooms.lua.

Runs OpenSummoners' verified map decoder (src/map_decode.c, host build) over every room map of the given unpacked exes
with its collision writer intercepted: what a cell (tile code, shape) makes solid never depends on anything else (0
ambiguous keys over 343k + 348k cells, EN 2012 + Steam SE), so the table is codes and small rectangles — numbers about
the engine, nothing of the maps.

    gen_tiles.py EXE [EXE ...]      prints the Lua table (paste between the TILES markers)
    gen_tiles.py --maps DIR EXE     unpacks the room maps into DIR (scratch, never the repo): host.lua's input
"""
import collections, os, subprocess, sys, tempfile

OSS = "/opt/src/OpenSummoners"
sys.path.insert(0, OSS + "/tools/extract")
from map_sweep import all_data_resources  # noqa: E402

C = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "map_data.h"
#include "map_grid.h"
#include "map_decode.h"
static int g_x, g_y;
void __wrap_map_grid_emit_obj(uint8_t *g, int32_t p1, int32_t p2, int32_t w, int32_t h, uint16_t cls, uint16_t b, uint32_t slope, uint32_t d4, uint32_t dc) {
  (void)g; (void)b; (void)d4; (void)dc; printf(" %d,%d,%d,%d,%d,%x", p1 - g_x, p2 - g_y, w, h, cls, slope); }
static void dims(void *c, uint16_t b, int32_t *w, int32_t *h) { (void)c; (void)b; *w = *h = 32; }
int main(int n, char **v) {
  uint8_t *grid = map_grid_alloc();
  for (int i = 1; i < n; i++) {
    FILE *f = fopen(v[i], "rb"); fseek(f, 0, SEEK_END); long len = ftell(f); rewind(f);
    uint8_t *b = malloc(len); if (fread(b, 1, len, f) != (size_t)len) return 1; fclose(f);
    map_data m; memset(&m, 0, sizeof m); if (map_data_parse(&m, b, len)) return 2;
    map_grid_set_dims(grid, m.dim0, m.dim1);
    map_decode_cfg cfg; map_decode_cfg_init(&cfg, 4, MAP_DECODE_SCENE_PARAM3, 1);
    for (uint32_t z = 0; z < m.dim2; z++) for (uint32_t y = 0; y < m.dim1; y++) for (uint32_t x = 0; x < m.dim0; x++) {
      const uint32_t *c = (const uint32_t *)(b + 0x68 + 28 * ((size_t)(m.dim1 * z + y) * m.dim0 + x));
      if (!c[1]) continue;
      g_x = x; g_y = y; printf("%u %u|", c[1], c[4]); map_decode_cell(&m, grid, x, y, z, &cfg, dims, NULL); printf("\n"); }
    map_data_free(&m); free(b); }
  return 0; }
'''
# the engine's slope profiles: which way the floor runs
RISE, FALL = {0x5CC390, 0x5CC3B0, 0x5CC430}, {0x5CC3D0, 0x5CC3F0, 0x5CC410}


def kind(cls, slope):               # 1 solid, 2 platform (from above only), 3 slope / , 4 slope \
    return (3 if slope in RISE else 4 if slope in FALL else 1) if slope else (1 if cls == 10 else 2)


def room_maps(exe):
    return {i: b for i, b in all_data_resources(open(exe, "rb").read()).items() if b[0x34:0x34 + 17] == b"MSD_SOTES_MAPDATA"}


def main():
    if sys.argv[1] == "--maps":
        os.makedirs(sys.argv[2], exist_ok=True)
        for i, b in room_maps(sys.argv[3]).items():
            open(f"{sys.argv[2]}/{i}", "wb").write(b)
        return
    keys = collections.defaultdict(set)
    with tempfile.TemporaryDirectory() as t:
        open(t + "/s.c", "w").write(C)
        subprocess.check_call(["gcc", "-O1", "-I" + OSS + "/src", t + "/s.c"] + [f"{OSS}/src/map_{n}.c" for n in ("decode", "data", "grid")]
                              + ["-Wl,--wrap=map_grid_emit_obj", "-o", t + "/s"])
        for n, exe in enumerate(sys.argv[1:]):
            files = []
            for i, b in room_maps(exe).items():
                files.append(f"{t}/{n}-{i}"); open(files[-1], "wb").write(b)
            for line in subprocess.check_output([t + "/s"] + files, text=True).splitlines():
                k, v = line.split("|")
                keys[tuple(map(int, k.split()))].add(v.strip())
    assert all(len(v) == 1 for v in keys.values()), "a tile's solidity depends on more than (code, shape)"
    tiles = collections.defaultdict(dict)
    for (code, shape), v in sorted(keys.items()):
        r = [s.split(",") for s in next(iter(v)).split()]
        if r:
            tiles[code][shape] = ", ".join(f"{x},{y},{w},{h},{kind(int(c), int(s, 16))}" for x, y, w, h, c, s in r)
    same = collections.defaultdict(list)
    for code, s in tiles.items():
        same["{ " + ", ".join(f"[{k}] = {{ {v} }}" for k, v in sorted(s.items())) + " }"].append(code)
    print("local TILES = {}")
    for body, codes in same.items():
        print("for _, c in ipairs({ " + ", ".join(map(str, codes)) + " }) do TILES[c] = " + body + " end")


main()
