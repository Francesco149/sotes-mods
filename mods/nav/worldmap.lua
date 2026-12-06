-- worldmap.lua — the Navigator's world map: painted once (procedurally, in a hand-painted parchment style) the
-- first time it opens, then drawn with the live markers: where you are, the objective, the route between them.
-- The game has no world map of its own (and none was ever published), so the layout is ours: each area sits where
-- the game's doors say it is (an exit at a room's west end leads west, ...), roads = the area table's exits.
local mod = ...
local floor, min, max, abs, sqrt, sin, cos, pi = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin, math.cos, math.pi
local bit = require('bit')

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

local function paint()
  local img = mod.image.new(W, H)
  local px = img.px
  local land = {}
  for y = 0, H - 1 do
    if y % 16 == 0 then coroutine.yield() end
    for x = 0, W - 1 do
      local L = land_field(x, y)
      local lk = lake_field(x, y)
      land[y * W + x] = (L > 1.0 and lk < 0) and 1 or 0
    end
  end
  for y = 0, H - 1 do
    if y % 16 == 0 then coroutine.yield() end
    for x = 0, W - 1 do
      local i = y * W + x
      local grain = fbm(x / 3, y / 3, 2)
      local cloud = fbm(x / 90 + 7, y / 90, 4)
      -- parchment
      local r, g, b = 232 + 14 * cloud, 214 + 12 * cloud, 172 + 8 * cloud
      local L = land[i] == 1
      -- distance-ish to the coast: count land in a small neighbourhood (watercolor edge darkening)
      local edge = 0
      for _, d in ipairs({ { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }, { 4, 0 }, { -4, 0 }, { 0, 4 }, { 0, -4 } }) do
        local xx, yy = x + d[1], y + d[2]
        if xx >= 0 and yy >= 0 and xx < W and yy < H and land[yy * W + xx] ~= land[i] then edge = edge + 1 end
      end
      if L then
        local t = fbm(x / 40 + 3, y / 40 + 9, 4)
        r, g, b = mix(r, mix(176, 140, t), 0.55), mix(g, mix(196, 170, t), 0.55), mix(b, mix(120, 96, t), 0.55)
        if edge > 0 then r, g, b = r * 0.78, g * 0.74, b * 0.66 end        -- the inked coast
      else
        local t = fbm(x / 50 + 11, y / 50 + 2, 4)
        local wr, wg, wb = mix(150, 120, t), mix(190, 170, t), mix(196, 186, t)
        r, g, b = mix(r, wr, 0.55), mix(g, wg, 0.55), mix(b, wb, 0.55)
        if edge > 0 then r, g, b = r * 0.86, g * 0.9, b * 0.94 end
        -- ripple strokes near the coast
        if edge == 0 and hash(floor(x / 9), floor(y / 5)) > 0.93 and (x % 9) < 5 and (y % 5) == 0 then
          r, g, b = r * 0.88, g * 0.92, b * 0.96
        end
      end
      local k = (grain - 0.5) * 18
      -- vignette + burnt edge
      local ex, ey = min(x, W - 1 - x) / 40, min(y, H - 1 - y) / 40
      local v = min(1, min(ex, ey))
      local burn = (1 - v) * (0.55 + 0.45 * fbm(x / 14, y / 14, 3))
      r, g, b = (r + k) * (1 - burn * 0.55), (g + k) * (1 - burn * 0.62), (b + k) * (1 - burn * 0.75)
      local p = i * 4
      px[p], px[p + 1], px[p + 2], px[p + 3] = max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)), 255
    end
  end
  local function put(x, y, r, g, b, a)
    x, y = floor(x), floor(y)
    if x < 0 or y < 0 or x >= W or y >= H then return end
    local p = (y * W + x) * 4
    local t = (a or 255) / 255
    px[p] = px[p] + (r - px[p]) * t; px[p + 1] = px[p + 1] + (g - px[p + 1]) * t; px[p + 2] = px[p + 2] + (b - px[p + 2]) * t
  end
  local function disc(cx, cy, rad, r, g, b, a)
    for y = floor(cy - rad), floor(cy + rad) do
      for x = floor(cx - rad), floor(cx + rad) do
        local d = sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
        if d <= rad then put(x, y, r, g, b, (a or 255) * min(1, rad - d + 0.5)) end
      end
    end
  end
  local function is_land(x, y)
    x, y = floor(x), floor(y)
    return x >= 0 and y >= 0 and x < W and y < H and land[y * W + x] == 1
  end
  local function near_node(x, y, r)
    for _, n in pairs(NODES) do if abs(x - n[1]) < r and abs(y - n[2]) < r * 0.8 then return true end end
    return false
  end
  -- mountains: painted ridges on the high ground (north and the east cave range)
  for k = 1, 340 do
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
    local x, y = hash(k, 11) * W, hash(k, 12) * H
    local f = fbm(x / 70 + 21, y / 70 + 3, 3)
    if f > 0.56 and is_land(x, y) and not near_node(x, y, 18) then
      local s = 2.2 + hash(k, 13) * 1.8
      disc(x + 0.8, y + 1.2, s, 60, 70, 40, 90)
      disc(x, y, s, 92 + 30 * hash(k, 14), 128 + 24 * hash(k, 15), 70, 235)
      put(x - s * 0.4, y - s * 0.4, 160, 190, 120, 200)
    end
  end
  base = { img = img, put = put, disc = disc }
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
-- painted in slices (a coroutine, 16 rows a step) from the first frames after load: opening the map never stalls
local painter
function M.warm()
  if base then return true end
  painter = painter or coroutine.create(paint)
  local ok, err = coroutine.resume(painter)
  if not ok then error(err) end
  return base ~= nil
end
function M.draw(gfx, vw, nav, st, now)
  while not base do M.warm() end
  local ox = floor((vw - W) / 2)
  if ox > 0 then gfx.fill(0, 0, ox, H, 24, 16, 10, 255); gfx.fill(ox + W, 0, vw - ox - W, H, 24, 16, 10, 255) end
  gfx.image(base.img, ox, 0)
  local rooms = nav.rooms()
  -- roads between connected areas
  local drawn = {}
  for k, r in pairs(rooms) do
    local g = floor(k / 1000)
    for _, e in ipairs(r.exits or {}) do
      local h = floor(e.to / 1000)
      local a, b = NODES[g], NODES[h]
      local id = min(g, h) .. '-' .. max(g, h)
      if a and b and g ~= h and not drawn[id] then
        drawn[id] = true
        line(gfx, ox + a[1], a[2], ox + b[1], b[2], 120, 84, 50, 200, 7, 2)
      end
    end
  end
  -- the route to the objective (area by area)
  local cur = st.room and floor(st.room / 1000)
  local shown = nav.shown_step and nav.shown_step() or st.step
  local goal = shown and shown.room and floor(shown.room / 1000)
  if st.room and shown and shown.room then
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
    if rooms and next(rooms) and (nav.names[g] or n[4] or n[3] ~= 'road') then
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
  if goal and NODES[goal] and goal ~= cur then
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
  -- the hint + legend
  local here = cur and (NODES[cur] and (NODES[cur][4] or nav.names[cur]) or nav.group_name(cur)) or '?'
  local main, sub, keyh = nav.hint_lines()
  local lines = {}
  if main then
    local full = main
    if (st.level or 0) > 0 then full = 'Next: ' .. ((goal and goal ~= cur) and (nav.group_name(goal) .. ' - ') or '') .. main end
    lines = nav.wrap(full, 570, 13)
  end
  local bh = 24 + 19 * #lines
  gfx.fill(ox + 20, 468 - bh, 600, bh, 30, 20, 10, 170)
  gfx.text(ox + 30, 472 - bh, 'You are in: ' .. here, { size = 13, r = 255, g = 236, b = 170 })
  for i, ln in ipairs(lines) do gfx.text(ox + 30, 472 - bh + 19 * i, ln, { size = 13, r = 255, g = 214, b = 120 }) end
  if keyh then gfx.text(ox + 612, 472 - bh, keyh, { size = 11, align = 'right', r = 200, g = 190, b = 160, bold = false }) end
  gfx.text(ox + 612, 22, 'M: close', { size = 11, align = 'right', r = 90, g = 60, b = 30, outline = false, bold = false })
end
M.nodes = NODES
return M
