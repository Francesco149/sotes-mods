-- worldmap.lua — the Navigator's world map: painted once (procedurally, in a hand-painted parchment style) the
-- first time it opens, then drawn with the live markers: where you are, the objective, the route between them.
-- The game has no world map of its own (and none was ever published), so the layout is ours: each area sits where
-- the game's doors say it is (an exit at a room's west end leads west, ...), roads = the area table's exits.
local mod = ...
local floor, min, max, abs, sqrt, sin, cos, pi = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi
local bit = require('bit')
local ffi = require('ffi')

-- Painting costs seconds of interpreted Lua (Steam Deck: ~6 s of the engine thread at 768 wide), so it runs in
-- slices of SLICE seconds a frame (os.clock; longer ones while the map is up), and the finished sheet is cached in mod.data_dir: later boots load it.
-- Bump CACHE_VER whenever the painting changes.
local SLICE, CACHE_VER = 0.003, 1
local clock = os.clock
local slice_t0, slice = 0, SLICE
local function tick() if clock() - slice_t0 > slice then coroutine.yield() end end

-- area group -> {x, y (640 x 480 canvas), kind, label (nil = the game's own area title)}
local NODES = {
  [210] = { 384, 262, 'town' },
  [250] = { 362, 196, 'shrine' },
  [225] = { 440, 266, 'road' },
  [230] = { 492, 250, 'school' },
  [235] = { 546, 258, 'road' },
  [240] = { 598, 212, 'cave' },
  [245] = { 612, 176, 'cave' },
  [340] = { 540, 322, 'road' },
  [350] = { 494, 364, 'cave' },
  [345] = { 584, 352, 'valley' },
  [360] = { 574, 412, 'town' },
  [370] = { 620, 446, 'cave' },
  [380] = { 632, 380, 'shrine' },
  [260] = { 296, 250, 'road' },
  [410] = { 286, 168, 'tower' },
  [330] = { 222, 214, 'cave' },
  [265] = { 196, 282, 'road' },
  [270] = { 262, 344, 'town' },
  [320] = { 318, 396, 'cave' },
  [280] = { 214, 382, 'road' },
  [290] = { 168, 414, 'cave' },
  [300] = { 104, 262, 'city' },
  [310] = { 92, 208, 'manor' },
  [390] = { 52, 182, 'grave' },
  [400] = { 40, 146, 'cave' },
  [420] = { 140, 150, 'road' },
  [430] = { 82, 106, 'fort' },
  [440] = { 182, 82, 'tower' },
  [450] = { 470, 110, 'tower' },
  [980] = { 404, 304, 'cave' },
}
local LAKE = { 214, 318, 52, 30 }               -- Loch Carudale: centre, radii
local W, H = 640, 480
-- the layout above is drawn on a 40..626 x 82..446 sheet: fit it inside the margins (room for labels + the sea)
do
  local function fx(x) return floor(92 + (x - 40) * (456 / 586) + 0.5) end
  local function fy(y) return floor(84 + (y - 82) * (312 / 364) + 0.5) end
  for _, n in pairs(NODES) do n[1], n[2] = fx(n[1]), fy(n[2]) end
  LAKE[1], LAKE[2], LAKE[3], LAKE[4] = fx(LAKE[1]), fy(LAKE[2]), floor(LAKE[3] * 0.8), floor(LAKE[4] * 0.86)
end

-- ── noise ──
local function hash(x, y)
  local h = bit.bxor(x * 374761393, y * 668265263)
  h = bit.bxor(h, bit.rshift(h, 13)) * 1274126177
  return bit.band(bit.bxor(h, bit.rshift(h, 16)), 0xffff) / 65535
end
local function vnoise(x, y)
  local xi, yi = floor(x), floor(y)
  local xf, yf = x - xi, y - yi
  local u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
  local a, b, c, d = hash(xi, yi), hash(xi + 1, yi), hash(xi, yi + 1), hash(xi + 1, yi + 1)
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
end
local function fbm(x, y, oct)
  local s, a, f, n = 0, 0.5, 1, 0
  for _ = 1, oct or 4 do s = s + a * vnoise(x * f, y * f); n = n + a; a = a * 0.5; f = f * 2.03 end
  return s / n
end

-- ── the painted base ──
local base
local function land_field(x, y)
  local s = 0
  for _, n in pairs(NODES) do
    local dx, dy = (x - n[1]) / 54, (y - n[2]) / 48
    s = s + 1 / (1 + dx * dx + dy * dy)
  end
  -- the sea closes in on an irregular oval (bays and capes from a slow noise on the radius)
  local dx, dy = (x - W / 2) / (W * 0.47), (y - H / 2 - 8) / (H * 0.45)
  local d = sqrt(dx * dx + dy * dy) + (fbm(x / 110 + 31, y / 110 + 17, 3) - 0.5) * 0.45
  local e = max(0, min(1, (1.0 - d) / 0.22))
  return (s + (fbm(x / 60, y / 60, 4) - 0.5) * 1.1) * (0.2 + 0.8 * e)
end
local function lake_field(x, y)
  local dx, dy = (x - LAKE[1]) / LAKE[3], (y - LAKE[2]) / LAKE[4]
  return 1 - sqrt(dx * dx + dy * dy) + (fbm(x / 25 + 40, y / 25, 3) - 0.5) * 0.5
end
local function mix(a, b, t) return a + (b - a) * t end

-- ── the wide sheet's side seas: a legend card + a ship (west), a compass rose + a sea serpent (east) ──
-- (painted into the base; the legend's icons and words, and the rose's N, are drawn per frame: decor_overlay)
local function decor_layout(PW, off)
  local lx, rx = floor(off / 2), PW - floor(off / 2)
  local cw = min(96, off - 12)
  return { lx = lx, rx = rx, card = { lx - floor(cw / 2), 58, cw, 172 }, rose = { rx, 134, min(38, floor(off / 2) - 12) },
           ship = { lx, 336 }, serpent = { rx, 318 } }
end
local function decorate(put, PW, off)
  local D = decor_layout(PW, off)
  local function tri(x1, y1, x2, y2, x3, y3, r, g, b, a)
    local x0, x9 = floor(min(x1, x2, x3)), floor(max(x1, x2, x3)) + 1
    local y0, y9 = floor(min(y1, y2, y3)), floor(max(y1, y2, y3)) + 1
    local d = (y2 - y3) * (x1 - x3) + (x3 - x2) * (y1 - y3)
    if d == 0 then return end
    for y = y0, y9 do
      for x = x0, x9 do
        local px, py = x + 0.5, y + 0.5
        local l1 = ((y2 - y3) * (px - x3) + (x3 - x2) * (py - y3)) / d
        local l2 = ((y3 - y1) * (px - x3) + (x1 - x3) * (py - y3)) / d
        if l1 >= 0 and l2 >= 0 and l1 + l2 <= 1 then put(x, y, r, g, b, a) end
      end
    end
  end
  local function rect(x, y, w, h, r, g, b, a) for yy = y, y + h - 1 do for xx = x, x + w - 1 do put(xx, yy, r, g, b, a) end end end
  local function ring(cx, cy, rad, wdt, r, g, b, a)
    for y = floor(cy - rad - 1), floor(cy + rad + 1) do
      for x = floor(cx - rad - 1), floor(cx + rad + 1) do
        local d = sqrt((x + 0.5 - cx) ^ 2 + (y + 0.5 - cy) ^ 2)
        local e = wdt / 2 - abs(d - rad)
        if e > -0.5 then put(x, y, r, g, b, a * min(1, e + 0.5)) end
      end
    end
  end
  -- legend card: a pinned slip of the same parchment, a drop shadow, an inked border
  local c = D.card
  rect(c[1] + 3, c[2] + 3, c[3], c[4], 40, 30, 20, 90)
  for y = c[2], c[2] + c[4] - 1 do
    for x = c[1], c[1] + c[3] - 1 do
      local cl = fbm(x / 30 + 70, y / 30, 3)
      put(x, y, 238 + 10 * cl, 222 + 10 * cl, 182 + 8 * cl, 255)
    end
  end
  rect(c[1], c[2], c[3], 1, 110, 76, 44, 255); rect(c[1], c[2] + c[4] - 1, c[3], 1, 110, 76, 44, 255)
  rect(c[1], c[2], 1, c[4], 110, 76, 44, 255); rect(c[1] + c[3] - 1, c[2], 1, c[4], 110, 76, 44, 255)
  rect(c[1] + 3, c[2] + 3, c[3] - 6, 1, 150, 112, 70, 200); rect(c[1] + 3, c[2] + c[4] - 4, c[3] - 6, 1, 150, 112, 70, 200)
  rect(c[1] + 3, c[2] + 3, 1, c[4] - 6, 150, 112, 70, 200); rect(c[1] + c[3] - 4, c[2] + 3, 1, c[4] - 6, 150, 112, 70, 200)
  for k = -2, 2 do for j = -2, 2 do if k * k + j * j <= 5 then put(c[1] + c[3] / 2 + k, c[2] - 1 + j, 170, 40, 36, 255) end end end
  -- compass rose: two rings, eight points (the four winds long), each point halved light / dark
  local cx, cy, R = D.rose[1], D.rose[2], D.rose[3]
  ring(cx, cy, R * 0.78, 2, 90, 62, 38, 230); ring(cx, cy, R * 0.70, 1, 90, 62, 38, 200)
  for k = 0, 7 do
    local a = k * math.pi / 4 - math.pi / 2
    local len = (k % 2 == 0) and R or R * 0.58
    local wdt = (k % 2 == 0) and R * 0.17 or R * 0.12
    local tx, ty = cx + math.cos(a) * len, cy + math.sin(a) * len
    local nx, ny = -math.sin(a) * wdt, math.cos(a) * wdt
    local dark = (k % 2 == 0) and { 96, 60, 34 } or { 128, 92, 58 }
    tri(cx, cy, tx, ty, cx + nx, cy + ny, dark[1], dark[2], dark[3], 255)
    tri(cx, cy, tx, ty, cx - nx, cy - ny, 240, 226, 190, 255)
  end
  for k = 0, 7 do                                   -- the light halves' ink edge
    local a = k * math.pi / 4 - math.pi / 2
    local len = (k % 2 == 0) and R or R * 0.58
    for t = 0, len, 0.5 do put(cx + math.cos(a) * t, cy + math.sin(a) * t, 80, 52, 30, 200) end
  end
  ring(cx, cy, 2.5, 2, 170, 40, 36, 255)
  -- a ship under sail, heading west, a wake behind it
  local sx, sy = D.ship[1], D.ship[2]
  for k = 0, 5 do rect(sx + 18 + k * 5, sy + 6 + (k % 2), 3, 1, 250, 250, 245, 150 - k * 20) end
  tri(sx - 17, sy - 1, sx + 17, sy - 1, sx + 13, sy + 6, 92, 58, 32, 255)
  tri(sx - 17, sy - 1, sx + 13, sy + 6, sx - 12, sy + 6, 92, 58, 32, 255)
  rect(sx - 15, sy - 1, 31, 1, 60, 36, 18, 255)
  rect(sx - 1, sy - 30, 2, 29, 70, 44, 24, 255); rect(sx + 9, sy - 21, 1, 20, 70, 44, 24, 255)
  tri(sx + 1, sy - 28, sx + 1, sy - 6, sx - 13, sy - 8, 244, 236, 214, 255)
  tri(sx + 10, sy - 20, sx + 10, sy - 5, sx + 2, sy - 6, 236, 228, 204, 255)
  for t = 0, 21 do put(sx - 13 + t * 14 / 22, sy - 8 - t * 20 / 22, 150, 130, 100, 200) end
  tri(sx + 1, sy - 30, sx + 1, sy - 26, sx + 8, sy - 28, 180, 46, 40, 255)
  -- a sea serpent: three coils out of the water, a head with a fin, ripples where it breaks the surface
  local ex, ey = D.serpent[1], D.serpent[2]
  local G1, G2 = { 84, 130, 96 }, { 52, 92, 66 }
  for k = 0, 2 do
    local hx = ex - 22 + k * 14
    for t = 0, 180, 6 do
      local a = math.rad(t)
      local rx2, ry2 = 6 - k, 8 - k * 1.5
      local x, y = hx - math.cos(a) * rx2, ey - math.sin(a) * ry2
      for w = -2, 2 do put(x, y + w * 0.6, w < 0 and G1[1] or G2[1], w < 0 and G1[2] or G2[2], w < 0 and G1[3] or G2[3], 255) end
    end
    rect(hx - 9 + k, ey + 2, 18 - 2 * k, 1, 250, 250, 245, 160)
  end
  tri(ex + 18, ey + 1, ex + 22, ey - 18, ex + 26, ey + 1, G2[1], G2[2], G2[3], 255)   -- neck
  tri(ex + 19, ey - 14, ex + 32, ey - 19, ex + 22, ey - 22, G1[1], G1[2], G1[3], 255)   -- head
  put(ex + 24, ey - 19, 250, 240, 200, 255)
  tri(ex + 17, ey - 8, ex + 13, ey - 20, ex + 21, ey - 14, 170, 70, 50, 230)             -- fin
  rect(ex + 16, ey + 2, 12, 1, 250, 250, 245, 160)
end
local function decor_overlay(gfx, vw, icon)
  local off = floor((vw - W) / 2)
  if off < 70 then return end
  local D = decor_layout(vw, off)
  local c = D.card
  gfx.text(D.lx, c[2] + 6, 'Legend', { size = 13, face = 'Georgia', r = 70, g = 40, b = 20, outline = false, align = 'center' })
  local rows = { { 'town', 'Town' }, { 'cave', 'Cave' }, { 'tower', 'Tower' }, { 'shrine', 'Shrine' },
                 { 'pin', 'You are here' }, { 'star', 'Next' }, { 'route', 'Route' } }
  for i, r in ipairs(rows) do
    local y = c[2] + 38 + (i - 1) * 19
    local ix = c[1] + 15
    if r[1] == 'pin' then
      gfx.fill(ix - 4, y - 9, 9, 9, 60, 10, 10, 255); gfx.fill(ix - 3, y - 8, 7, 7, 220, 40, 40, 255); gfx.fill(ix, y - 1, 1, 4, 60, 10, 10, 255)
    elseif r[1] == 'star' then
      for k = -4, 4 do local w = 4 - abs(k) gfx.fill(ix - w, y - 4 + k, 2 * w + 1, 1, 240, 190, 40, 255) end
    elseif r[1] == 'route' then
      gfx.fill(ix - 7, y - 2, 15, 3, 230, 170, 40, 255)
    else
      icon(gfx, r[1], ix, y + (r[1] == 'tower' and 6 or 0))
    end
    gfx.text(c[1] + 29, y - 7, r[2], { size = 10, face = 'Georgia', bold = false, r = 64, g = 38, b = 20, outline = false })
  end
  gfx.text(D.rose[1], D.rose[2] - D.rose[3] - 17, 'N', { size = 14, face = 'Georgia', r = 80, g = 46, b = 22, outline = false, align = 'center' })
end

-- painted PW wide (the view: 854 at 16:9): the 640 sheet's island in the middle, the sea and the parchment carried
-- out to the screen's edges (the burnt edge with them), the extra sea decorated (decorate)
local function paint(PW)
  PW = math.max(W, PW or W)
  local off = floor((PW - W) / 2)
  local img = mod.image.new(PW, H)
  local px = img.px
  local land = {}
  for y = 0, H - 1 do
    for x = 0, PW - 1 do
      if x % 64 == 0 then tick() end
      local mx = x - off
      local L = land_field(mx, y)
      local lk = lake_field(mx, y)
      land[y * PW + x] = (L > 1.0 and lk < 0) and 1 or 0
    end
  end
  for y = 0, H - 1 do
    for x = 0, PW - 1 do
      if x % 32 == 0 then tick() end
      local i = y * PW + x
      local mx = x - off                          -- (noise in sheet space: the island looks as it did at 4:3)
      local grain = fbm(mx / 3, y / 3, 2)
      local cloud = fbm(mx / 90 + 7, y / 90, 4)
      -- parchment
      local r, g, b = 232 + 14 * cloud, 214 + 12 * cloud, 172 + 8 * cloud
      local L = land[i] == 1
      -- distance-ish to the coast: count land in a small neighbourhood (watercolor edge darkening)
      local edge = 0
      for _, d in ipairs({ { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }, { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 } }) do
        local xx, yy = x + d[1], y + d[2]
        if xx >= 0 and yy >= 0 and xx < PW and yy < H and land[yy * PW + xx] ~= land[i] then edge = edge + 1 end
      end
      if L then
        local t = fbm(mx / 40 + 3, y / 40 + 9, 4)
        r, g, b = mix(r, mix(176, 140, t), 0.55), mix(g, mix(196, 170, t), 0.55), mix(b, mix(120, 96, t), 0.55)
        if edge > 0 then r, g, b = r * 0.78, g * 0.74, b * 0.66 end        -- the inked coast
      else
        local t = fbm(mx / 50 + 11, y / 50 + 2, 4)
        local wr, wg, wb = mix(150, 120, t), mix(190, 170, t), mix(196, 186, t)
        r, g, b = mix(r, wr, 0.55), mix(g, wg, 0.55), mix(b, wb, 0.55)
        if edge > 0 then r, g, b = r * 0.86, g * 0.9, b * 0.94 end
        -- ripple strokes near the coast
        if edge == 0 and hash(floor(mx / 9), floor(y / 5)) > 0.93 and (mx % 9) < 5 and (y % 5) == 0 then
          r, g, b = r * 0.88, g * 0.92, b * 0.96
        end
      end
      local k = (grain - 0.5) * 18
      -- vignette + burnt edge
      local ex, ey = min(x, PW - 1 - x) / 40, min(y, H - 1 - y) / 40
      local v = min(1, min(ex, ey))
      local burn = (1 - v) * (0.55 + 0.45 * fbm(mx / 14, y / 14, 3))
      r, g, b = (r + k) * (1 - burn * 0.55), (g + k) * (1 - burn * 0.62), (b + k) * (1 - burn * 0.75)
      local p = i * 4
      px[p], px[p + 1], px[p + 2], px[p + 3] = max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)), 255
    end
  end
  local function sput(x, y, r, g, b, a)          -- screen (image) coordinates
    x, y = floor(x), floor(y)
    if x < 0 or y < 0 or x >= PW or y >= H then return end
    local p = (y * PW + x) * 4
    local t = (a or 255) / 255
    px[p] = px[p] + (r - px[p]) * t; px[p + 1] = px[p + 1] + (g - px[p + 1]) * t; px[p + 2] = px[p + 2] + (b - px[p + 2]) * t
  end
  local function put(x, y, r, g, b, a) sput(x + off, y, r, g, b, a) end   -- sheet coordinates
  local function disc(cx, cy, rad, r, g, b, a)
    for y = floor(cy - rad), floor(cy + rad) do
      for x = floor(cx - rad), floor(cx + rad) do
        local d = sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
        if d <= rad then put(x, y, r, g, b, (a or 255) * min(1, rad - d + 0.5)) end
      end
    end
  end
  local function is_land(x, y)
    x, y = floor(x) + off, floor(y)
    return x >= 0 and y >= 0 and x < PW and y < H and land[y * PW + x] == 1
  end
  local function near_node(x, y, r)
    for _, n in pairs(NODES) do if abs(x - n[1]) < r and abs(y - n[2]) < r * 0.8 then return true end end
    return false
  end
  -- mountains: painted ridges on the high ground (north and the east cave range)
  for k = 1, 340 do
    tick()
    local x, y = hash(k, 1) * W, hash(k, 2) * H
    local hi = fbm(x / 120 + 5, y / 120 + 5, 3) + (1 - y / H) * 0.35 + (x > 560 and y < 260 and 0.3 or 0)
    if hi > 0.82 and is_land(x, y) and is_land(x, y + 10) and not near_node(x, y, 26) then
      local s = 6 + hash(k, 3) * 7
      for yy = 0, floor(s) do
        local half = yy * 0.9
        for xx = -floor(half), floor(half) do
          local shade = xx < 0 and 0.82 or 1.0
          put(x + xx, y - s + yy, 150 * shade, 128 * shade, 100 * shade, 230)
        end
        put(x - half, y - s + yy, 90, 66, 44, 255); put(x + half, y - s + yy, 90, 66, 44, 255)
      end
      for xx = -2, 2 do put(x + xx * 0.5, y - s + 1, 250, 248, 240, 200) end    -- snow cap
    end
  end
  -- forests: clusters of round painted trees
  for k = 1, 900 do
    tick()
    local x, y = hash(k, 11) * W, hash(k, 12) * H
    local f = fbm(x / 70 + 21, y / 70 + 3, 3)
    if f > 0.56 and is_land(x, y) and not near_node(x, y, 18) then
      local s = 2.2 + hash(k, 13) * 1.8
      disc(x + 0.8, y + 1.2, s, 60, 70, 40, 90)
      disc(x, y, s, 92 + 30 * hash(k, 14), 128 + 24 * hash(k, 15), 70, 235)
      put(x - s * 0.4, y - s * 0.4, 160, 190, 120, 200)
    end
  end
  if off >= 70 then decorate(sput, PW, off) end
  base = { img = img, put = put, disc = disc, pw = PW, off = off }
  return base
end

-- ── icons (painted per frame from fills: cheap and crisp) ──
local function icon(gfx, kind, x, y)
  local F = gfx.fill
  local dk = { 70, 44, 24 }
  if kind == 'town' or kind == 'city' or kind == 'school' or kind == 'manor' then
    local n = kind == 'city' and 3 or (kind == 'town' and 2 or 1)
    for i = 0, n - 1 do
      local hx = x - n * 5 + i * 10 + 1
      F(hx - 1, y - 5, 10, 9, dk[1], dk[2], dk[3], 255)
      F(hx, y - 4, 8, 7, 236, 226, 200, 255)
      F(hx + 3, y - 1, 2, 4, dk[1], dk[2], dk[3], 255)
      for r = 0, 4 do F(hx + 4 - r - 1, y - 6 - (4 - r), (r + 1) * 2 + 2, 1, kind == 'school' and 70 or 170, kind == 'school' and 90 or 60, kind == 'school' and 160 or 50, 255) end
    end
  elseif kind == 'tower' or kind == 'fort' then
    F(x - 4, y - 14, 9, 18, dk[1], dk[2], dk[3], 255)
    F(x - 3, y - 13, 7, 16, 200, 190, 170, 255)
    F(x - 5, y - 16, 11, 3, dk[1], dk[2], dk[3], 255)
    F(x - 1, y - 9, 2, 3, dk[1], dk[2], dk[3], 255)
  elseif kind == 'cave' or kind == 'valley' then
    F(x - 8, y - 6, 17, 10, dk[1], dk[2], dk[3], 255)
    F(x - 7, y - 5, 15, 8, 150, 130, 104, 255)
    F(x - 3, y - 2, 7, 6, 30, 20, 14, 255)
  elseif kind == 'shrine' then
    F(x - 7, y - 8, 15, 2, 170, 50, 40, 255)
    F(x - 5, y - 6, 2, 10, 170, 50, 40, 255)
    F(x + 4, y - 6, 2, 10, 170, 50, 40, 255)
    F(x - 6, y - 4, 13, 1, 170, 50, 40, 255)
  elseif kind == 'grave' then
    F(x - 3, y - 7, 7, 9, dk[1], dk[2], dk[3], 255)
    F(x - 2, y - 6, 5, 8, 190, 190, 184, 255)
  else                                            -- a road / wilderness: a waypost dot
    F(x - 2, y - 2, 5, 5, dk[1], dk[2], dk[3], 255)
    F(x - 1, y - 1, 3, 3, 230, 210, 160, 255)
  end
end

local function line(gfx, x0, y0, x1, y1, r, g, b, a, dash, wdt)
  local n = max(abs(x1 - x0), abs(y1 - y0))
  wdt = wdt or 2
  for i = 0, n, 1 do
    if not dash or (i % dash) < dash * 0.6 then
      local t = n > 0 and i / n or 0
      local wob = sin(i * 0.15 + x0) * 0.8
      gfx.fill(floor(x0 + (x1 - x0) * t + wob * (y1 - y0) / max(n, 1)), floor(y0 + (y1 - y0) * t - wob * (x1 - x0) / max(n, 1)), wdt, wdt, r, g, b, a)
    end
  end
end

local M = {}
M.order = {}
for k in pairs(NODES) do M.order[#M.order + 1] = k end
table.sort(M.order, function(a, b) return NODES[a][1] < NODES[b][1] end)
-- label placement, once, all together (measured in the font that is really there: Georgia on Windows is wider than
-- wine's stand-in, and a greedy west-to-east pass then had to settle on a spot over an icon): each label gets the
-- candidate spot (below / above / beside its icon, shifted) that covers the least of the icons (weighted x4) and of
-- the other labels; a few rounds of moving each label to its best spot given all the others.
local function icon_box(kind, x, y)             -- what icon() paints
  if kind == 'town' or kind == 'city' or kind == 'school' or kind == 'manor' then
    local n = kind == 'city' and 3 or (kind == 'town' and 2 or 1)
    return { x - n * 5 - 1, y - 11, x + n * 5 + 1, y + 4 }
  elseif kind == 'tower' or kind == 'fort' then return { x - 5, y - 16, x + 6, y + 4 }
  elseif kind == 'cave' or kind == 'valley' then return { x - 8, y - 6, x + 9, y + 4 }
  elseif kind == 'shrine' then return { x - 7, y - 8, x + 8, y + 4 }
  elseif kind == 'grave' then return { x - 3, y - 7, x + 4, y + 2 }
  end
  return { x - 2, y - 2, x + 3, y + 3 }
end
local layout
local function area(r, b)
  local ox, oy = min(r[3], b[3]) - max(r[1], b[1]), min(r[4], b[4]) - max(r[2], b[2])
  return (ox > 0 and oy > 0) and ox * oy or 0
end
function M.layout(gfx, labels)                  -- labels: {[g] = text} -> {[g] = {x (centre), y (top)}}
  if layout then return layout end
  local icons = {}
  for k, n in pairs(NODES) do icons[#icons + 1] = icon_box(n[3], n[1], n[2]) end
  local L = {}
  for g, text in pairs(labels) do
    local n = NODES[g]
    local w, h = gfx.text(0, 0, text, { size = 12, face = 'Georgia', bold = true, measure = true })
    w, h = w or 80, h or 14
    local ib = icon_box(n[3], n[1], n[2])
    local cands = {}
    for _, dy in ipairs({ ib[4] + 1 - n[2], ib[2] - h - 1 - n[2], ib[4] + 12 - n[2], ib[2] - h - 12 - n[2] }) do
      for _, dx in ipairs({ 0, w / 2 - 8, -(w / 2 - 8), w / 4, -w / 4 }) do cands[#cands + 1] = { n[1] + dx, n[2] + dy } end
    end
    local my = floor((ib[2] + ib[4]) / 2 - h / 2)
    cands[#cands + 1] = { ib[3] + 3 + w / 2, my }; cands[#cands + 1] = { ib[1] - 3 - w / 2, my }
    L[#L + 1] = { g = g, w = w, h = h, cands = cands, pick = 1 }
  end
  table.sort(L, function(a, b) return NODES[a.g][1] < NODES[b.g][1] end)
  local function rect(l, c) return { c[1] - l.w / 2 - 2, c[2] - 1, c[1] + l.w / 2 + 2, c[2] + l.h + 1 } end
  local function cost(l, k)
    local r = rect(l, l.cands[k])
    if r[1] < 24 or r[3] > W - 24 or r[2] < 48 or r[4] > H - 60 then return 1e9 end   -- on the sheet, clear of the banner
    local c = k * 0.5                           -- (ties: the plainer spot)
    for _, b in ipairs(icons) do c = c + 4 * area(r, b) end
    for _, o in ipairs(L) do if o ~= l and o.placed then c = c + area(r, rect(o, o.cands[o.pick])) end end
    return c
  end
  for round = 1, 6 do
    local moved = false
    for _, l in ipairs(L) do
      local best, bk = nil, l.pick
      for k = 1, #l.cands do local c = cost(l, k) if not best or c < best then best, bk = c, k end end
      if bk ~= l.pick or not l.placed then moved = moved or (l.placed and bk ~= l.pick); l.pick = bk end
      l.placed = true
    end
    if round > 1 and not moved then break end
  end
  layout = {}
  for _, l in ipairs(L) do layout[l.g] = { floor(l.cands[l.pick][1]), floor(l.cands[l.pick][2]) } end
  return layout
end
-- painted in slices (a coroutine, SLICE seconds a frame) from the first frames after load: opening the map never
-- stalls; the result is cached (mod.data_dir) so it is painted once per view width, not once per boot
local function cache_path(pw) return mod.data_dir and mod.fs.join(mod.data_dir, ('worldmap-v%d-%d.rgba'):format(CACHE_VER, pw)) end
local function cache_load(pw)
  local p = cache_path(pw)
  local n = max(W, pw) * H * 4
  if not (p and mod.fs.exists(p) and mod.fs.size(p) == n) then return nil end
  local data = mod.fs.read(p)
  if not data or #data ~= n then return nil end
  local img = mod.image.new(max(W, pw), H)
  ffi.copy(img.px, data, n)
  return { img = img, pw = max(W, pw), off = floor((max(W, pw) - W) / 2) }
end
local function cache_save(b)
  local p = cache_path(b.pw)
  if p then pcall(mod.fs.write, p, ffi.string(b.img.px, b.img.w * b.img.h * 4)) end
end
local painter, painter_w, tried_w
function M.warm(vw, long)                          -- long: the map is up and waiting, take more of each frame
  vw = vw or 640
  slice = long and 0.012 or SLICE
  if base and base.pw == max(W, vw) then return true end
  if tried_w ~= vw then
    tried_w = vw
    local ok, b = pcall(cache_load, vw)
    if ok and b then base, painter = b, nil; return true end
  end
  if not painter or painter_w ~= vw then painter, painter_w = coroutine.create(paint), vw end   -- (a new view width: repaint)
  slice_t0 = clock()
  local ok, err = coroutine.resume(painter, vw)
  if not ok then error(err) end
  if coroutine.status(painter) == 'dead' then painter = nil; if base then cache_save(base) end end
  return base ~= nil and base.pw == max(W, vw)
end
-- opt (init.lua options()): map_objective, map_hints, undiscovered = 'names' | 'hide' (only where you have been, and a "?"
-- where a road leads on)
function M.draw(gfx, vw, nav, st, now, opt)
  if not M.warm(vw, true) then                     -- opened before it was ever painted (the first minute of the first run)
    gfx.fill(0, 0, vw, H, 226, 208, 166, 255)
    gfx.text(floor(vw / 2), 226, 'Drawing the world map' .. ('.'):rep(1 + floor(now / 20) % 3), { size = 16, face = 'Georgia', r = 70, g = 40, b = 20, outline = false, align = 'center' })
    return
  end
  local ox = floor((vw - W) / 2)
  gfx.image(base.img, 0, 0)
  decor_overlay(gfx, vw, icon)
  local rooms = nav.rooms()
  local been, edge = {}, {}
  for k in pairs(nav.visited()) do been[floor(k / 1000)] = true end
  local all = opt.undiscovered == 'names'
  -- roads between connected areas
  local drawn = {}
  for k, r in pairs(rooms) do
    local g = floor(k / 1000)
    for _, e in ipairs(r.exits or {}) do
      local h = floor(e.to / 1000)
      local a, b = NODES[g], NODES[h]
      local id = min(g, h) .. '-' .. max(g, h)
      if a and b and g ~= h and not drawn[id] and (all or been[g] or been[h]) then
        drawn[id] = true
        edge[g], edge[h] = true, true
        line(gfx, ox + a[1], a[2], ox + b[1], b[2], 120, 84, 50, 200, 7, 2)
      end
    end
  end
  -- the route to the objective (area by area)
  local cur = st.room and floor(st.room / 1000)
  local shown = nav.shown_step and nav.shown_step() or st.step
  local goal = shown and shown.room and floor(shown.room / 1000)
  if opt.map_objective and st.room and shown and shown.room then
    local p = nav.path_to(st.room, shown.room)
    if p then
      local last
      for _, k in ipairs(p) do
        local g = floor(k / 1000)
        if g ~= last and NODES[g] then
          if last and NODES[last] then
            local a, b = NODES[last], NODES[g]
            line(gfx, ox + a[1], a[2], ox + b[1], b[2], 230, 170, 40, 255, 6, 3)
          end
          last = g
        end
      end
    end
  end
  -- area icons + names
  local labels = {}
  for g, n in pairs(NODES) do labels[g] = n[4] or nav.names[g] end
  local lay = M.layout(gfx, labels)
  for _, g in ipairs(M.order) do
    local n = NODES[g]
    if not all and not been[g] then
      if edge[g] then
        icon(gfx, 'road', ox + n[1], n[2])
        if not (opt.map_objective and g == goal) then gfx.text(ox + n[1], n[2] - 18, '?', { size = 15, face = 'Georgia', r = 150, g = 44, b = 30, outline = false, align = 'center' }) end
      end
    elseif rooms and next(rooms) and (nav.names[g] or n[4] or n[3] ~= 'road') then
      icon(gfx, n[3], ox + n[1], n[2])
      local label = n[4] or nav.names[g]
      if label then
        local p = lay[g]
        gfx.text(ox + p[1], p[2], label, { size = 12, face = 'Georgia', r = 64, g = 38, b = 20, outline = false, align = 'center' })
      end
    elseif rooms and next(rooms) then
      icon(gfx, 'road', ox + n[1], n[2])
    end
  end
  -- you are here: a pulsing red pin
  if cur and NODES[cur] then
    local n = NODES[cur]
    local p = (now % 40) < 20 and 1 or 0
    gfx.fill(ox + n[1] - 4 - p, n[2] - 26 - p, 9 + 2 * p, 9 + 2 * p, 60, 10, 10, 255)
    gfx.fill(ox + n[1] - 3 - p, n[2] - 25 - p, 7 + 2 * p, 7 + 2 * p, 220, 40, 40, 255)
    gfx.fill(ox + n[1], n[2] - 17, 1, 8, 60, 10, 10, 255)
  end
  -- the objective: a gold star
  if opt.map_objective and goal and NODES[goal] and goal ~= cur then
    local n = NODES[goal]
    local s = 5 + ((now % 30) < 15 and 1 or 0)
    for i = -s, s do
      local w = s - abs(i)
      gfx.fill(ox + n[1] - w, n[2] - 30 + i, 2 * w + 1, 1, 250, 200, 40, 255)
      gfx.fill(ox + n[1] + i, n[2] - 30 - floor(w / 2), 1, w + 1, 250, 200, 40, 255)
    end
  end
  -- cartouche
  gfx.fill(ox + 222, 12, 196, 30, 70, 44, 24, 230)
  gfx.fill(ox + 224, 14, 192, 26, 236, 220, 180, 255)
  gfx.text(ox + 320, 17, 'World Map', { size = 18, face = 'Georgia', r = 70, g = 40, b = 20, outline = false, align = 'center' })
  nav.map_bar(vw, nil, opt.map_hints)
  gfx.text(ox + 612, 22, nav.key_name(nav.map_key(), 'L3') .. ': close', { size = 11, align = 'right', r = 90, g = 60, b = 30, outline = false, bold = false })
end
M.nodes = NODES
return M
