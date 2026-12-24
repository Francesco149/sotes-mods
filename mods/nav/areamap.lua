-- areamap.lua — the map of the area you are in (a cave, a tower, a town): every room you have entered, its terrain, the
-- doors that join them, the ways you have not taken yet ("?") and where they leave the area.  It fills in as you explore:
-- what you have seen is the game's own record of the rooms you entered, so it follows the save you load.
-- Rooms are drawn from their map data (rooms.lua) at the places areas.lua gives them; a room that is not in there (one a
-- mod added) is put beside a room it leads to.
local mod = ...
local ffi = require('ffi')
local floor, min, max, abs, sqrt, sin = math.floor, math.min, math.max, math.abs, math.sqrt, math.sin
local H = 480
local TOP, BOTTOM, SIDE = 50, 78, 22               -- the sheet's margins (the title, the bar, the burnt edge)
local M = {}

-- ── slices ──  Painting is interpreted Lua: it runs as a coroutine, a few ms a frame (ahead of time while you walk, faster
-- while the map is up, which shows what is painted so far)
local clock = os.clock
local slice_t0, slice = 0, 0.002
local function tick() if clock() - slice_t0 > slice then coroutine.yield() end end

-- ── the paper ── (made once per view width: a 2 px grain, clouds from a coarse noise, a burnt edge)
local paper = {}
local function hash(x, y)
  local h = (x * 374761393 + y * 668265263) % 4294967296
  h = bit.bxor(h, bit.rshift(h, 13))
  return bit.band(bit.bxor(h * 1103, bit.rshift(h, 7)), 0xffff) / 65535
end
local function paint_paper(vw)
  local w, h = floor(vw / 2), H / 2
  local img = mod.image.new(vw, H)
  local px = ffi.cast('uint32_t *', img.px)
  local CW = 24                                     -- the clouds' lattice, in 2 px steps
  local lat = {}
  for j = 0, floor(h / CW) + 1 do for i = 0, floor(w / CW) + 1 do lat[j * 64 + i] = hash(i + 3, j + 9) end end
  for y = 0, h - 1 do
    tick()
    local j, fy = floor(y / CW), (y % CW) / CW
    fy = fy * fy * (3 - 2 * fy)
    local row = px + 2 * y * vw
    for x = 0, w - 1 do
      local i, fx = floor(x / CW), (x % CW) / CW
      fx = fx * fx * (3 - 2 * fx)
      local o = j * 64 + i
      local a, b = lat[o] + (lat[o + 1] - lat[o]) * fx, lat[o + 64] + (lat[o + 65] - lat[o + 64]) * fx
      local c = a + (b - a) * fy
      local e = min(min(x, w - 1 - x), min(y, h - 1 - y)) / 18
      local burn = e < 1 and (1 - e) * (0.6 + 0.8 * c) or 0
      local k = (hash(x, y) - 0.5) * 9 + 15 * c
      local r, g, bl = (222 + k) * (1 - burn * 0.5), (203 + k) * (1 - burn * 0.58), (160 + k) * (1 - burn * 0.72)
      local v = 0xff000000 + floor(max(0, bl)) * 65536 + floor(max(0, g)) * 256 + floor(max(0, r))
      row[2 * x], row[2 * x + 1] = v, v
    end
    if vw % 2 == 1 then row[vw - 1] = row[vw - 2] end
    ffi.copy(row + vw, row, vw * 4)
  end
  paper = { w = vw, img = img }
end

-- ── where the rooms sit ──
local PLACES
local placed = {}                                   -- group -> {[key] = {x, y}} (cells)
local function places(g, nav)
  if placed[g] then return placed[g] end
  if not PLACES then
    local f = loadfile(mod.dir .. 'areas.lua')
    PLACES = f and f() or {}
  end
  local R, rooms = nav.R, nav.rooms()
  local P, box = {}, {}
  local function put(k, geo, x, y)
    P[k] = { x, y }
    box[#box + 1] = { x + geo.x0, y + geo.y0, x + geo.x1, y + geo.y1 }
  end
  for a, x, y in (PLACES[g] or ''):gmatch('(%d+) (%-?%d+) (%-?%d+)') do
    local k = g * 1000 + tonumber(a)
    local geo = R.geo(rooms[k], tick)
    if geo then put(k, R.reach(geo, tick), tonumber(x), tonumber(y)) end
  end
  -- the others: as near as they fit to the door that leads to them
  local left, more = {}, true
  for _, k in ipairs(nav.group(g)) do if not P[k] and R.geo(rooms[k], tick) then left[#left + 1] = k end end
  local function fit(k, wx, wy)
    local geo = R.reach(R.geo(rooms[k]), tick)
    for r = 0, 400, 4 do
      tick()
      for i = 0, max(0, floor(r / 4) * 8 - 1) do
        local s, t = floor(i / max(1, floor(r / 4) * 2)), i % max(1, floor(r / 4) * 2) * 4 - r
        local x, y = wx + (s == 0 and t or s == 1 and r or s == 2 and -t or -r), wy + (s == 0 and -r or s == 1 and t or s == 2 and r or -t)
        local ok = true
        for _, b in ipairs(box) do
          if x + geo.x0 < b[3] + 3 and x + geo.x1 > b[1] - 3 and y + geo.y0 < b[4] + 3 and y + geo.y1 > b[2] - 3 then ok = false break end
        end
        if ok then return put(k, geo, floor(x), floor(y)) end
      end
      if #box == 0 then return put(k, geo, 0, 0) end
    end
  end
  while more and #left > 0 do
    more = false
    for i = #left, 1, -1 do
      local k = left[i]
      for _, d in ipairs(R.geo(rooms[k]).doors) do
        local o = d.to and P[d.to] and R.arrival(R.geo(rooms[d.to]), k, d.back)
        if o then
          fit(k, floor(P[d.to][1] + (o.x - d.x) / 3200), floor(P[d.to][2] + (o.y - d.y) / 3200))
          table.remove(left, i); more = true
          break
        end
      end
    end
    if not more and #left > 0 and #box == 0 then fit(table.remove(left), 0, 0); more = true end
  end
  for _, k in ipairs(left) do fit(k, 0, 0) end
  placed[g] = P
  return P
end

-- ── the sheet of one area, as far as it is explored ──
local INK = { 74, 46, 24 }
local function build(vw, nav, g, seen)
  local R, rooms = nav.R, nav.rooms()
  local areas = {}
  for k in pairs(seen) do areas[floor(k / 1000)] = true end
  if paper.w ~= vw then paint_paper(vw) end
  local P = places(g, nav)
  local list, x0, y0, x1, y1 = {}, 1e9, 1e9, -1e9, -1e9
  for _, k in ipairs(nav.group(g)) do
    local geo = seen[k] and P[k] and R.geo(rooms[k])
    if geo then
      list[#list + 1] = geo
      local p = P[k]
      x0, y0, x1, y1 = min(x0, p[1] + geo.x0), min(y0, p[2] + geo.y0), max(x1, p[1] + geo.x1), max(y1, p[2] + geo.y1)
    end
  end
  if #list == 0 then return nil end
  -- the scale: what is explored fits the sheet (at most 4 px a cell; whole pixels a cell unless that would not fit)
  local uw, uh = vw - 2 * SIDE - 12, H - TOP - BOTTOM
  local sc = min(4, uw / (x1 - x0), uh / (y1 - y0))
  if sc >= 2 then sc = floor(sc) end
  local ox = floor(vw / 2 - (x0 + x1) / 2 * sc)
  local oy = floor(TOP + uh / 2 - (y0 + y1) / 2 * sc)
  local img = mod.image.new(vw, H)
  local S = { g = g, vw = vw, sc = sc, img = img, rooms = {}, doors = {}, links = {}, n = #list, P = P, ox = ox, oy = oy }
  local px = img.px
  ffi.copy(px, paper.img.px, vw * H * 4)
  M.sheet = S                                       -- (up while it is being painted)
  local function put(x, y, r, gg, b, a)
    if x < 0 or y < 0 or x >= vw or y >= H then return end
    local p = (y * vw + x) * 4
    local t = a / 255
    px[p] = px[p] + (r - px[p]) * t; px[p + 1] = px[p + 1] + (gg - px[p + 1]) * t; px[p + 2] = px[p + 2] + (b - px[p + 2]) * t
  end
  function S.at(k, wx, wy)                          -- a place in a room (world centi-px) -> the sheet
    local p = P[k]
    return floor(ox + (p[1] + wx / 3200) * sc + 0.5), floor(oy + (p[2] + wy / 3200) * sc + 0.5)
  end
  for _, geo in ipairs(list) do
    local p, cols, vis, kind = P[geo.key], geo.cols, geo.vis, geo.kind
    local bx, by = ox + p[1] * sc, oy + p[2] * sc
    local function V(x, y) if x < 0 or y < 0 or x >= cols or y >= geo.rows then return 0 end return vis[y * cols + x] end
    for cy = geo.y0, geo.y1 - 1 do
      tick()
      local py0, py1 = floor(by + cy * sc), floor(by + (cy + 1) * sc) - 1
      for cx = geo.x0, geo.x1 - 1 do
        local i = cy * cols + cx
        local v = vis[i]
        if v ~= 0 then
          local px0, px1 = floor(bx + cx * sc), floor(bx + (cx + 1) * sc) - 1
          local kd = kind[i]
          if v == 1 then
            local n = ((cx * 7 + cy * 13) % 5) - 2
            for y = py0, py1 do for x = px0, px1 do put(x, y, 250 + n, 241 + n, 214 + n, 235) end end
            if kd == 2 then for x = px0, px1 do put(x, py0, 140, 98, 52, 255) end
            elseif kd >= 3 then                     -- a slope: the ground below its diagonal
              local w, h = px1 - px0 + 1, py1 - py0 + 1
              for x = 0, w - 1 do
                local up = kd == 3 and x or w - 1 - x
                for y = h - 1 - floor((up + 0.5) * h / w), h - 1 do put(px0 + x, py0 + y, 150, 116, 74, 255) end
              end
            end
            if cy == 0 or cx == 0 or cx == cols - 1 or cy == geo.rows - 1 then      -- open to the map's edge (the sky): a faint line
              if cy == 0 then for x = px0, px1 do put(x, py0, INK[1], INK[2], INK[3], 90) end end
              if cy == geo.rows - 1 then for x = px0, px1 do put(x, py1, INK[1], INK[2], INK[3], 90) end end
              if cx == 0 then for y = py0, py1 do put(px0, y, INK[1], INK[2], INK[3], 90) end end
              if cx == cols - 1 then for y = py0, py1 do put(px1, y, INK[1], INK[2], INK[3], 90) end end
            end
          else                                      -- rock: darker inked where it meets the open space, thinning out behind
            local u, d, l, r = V(cx, cy - 1) == 1, V(cx, cy + 1) == 1, V(cx - 1, cy) == 1, V(cx + 1, cy) == 1
            local near = u or d or l or r or V(cx - 1, cy - 1) == 1 or V(cx + 1, cy - 1) == 1 or V(cx - 1, cy + 1) == 1 or V(cx + 1, cy + 1) == 1
            local a = near and 255 or 120
            local n = ((cx * 5 + cy * 3) % 7) * 2 - 6
            for y = py0, py1 do for x = px0, px1 do put(x, y, 164 + n, 130 + n, 86 + n, a) end end
            if u then for x = px0, px1 do put(x, py0, INK[1], INK[2], INK[3], 255) end end
            if d then for x = px0, px1 do put(x, py1, INK[1], INK[2], INK[3], 255) end end
            if l then for y = py0, py1 do put(px0, y, INK[1], INK[2], INK[3], 255) end end
            if r then for y = py0, py1 do put(px1, y, INK[1], INK[2], INK[3], 255) end end
          end
        end
      end
    end
  end
  -- the ways between the rooms: a dotted trail from door to door
  local done = {}
  local function trail(ax, ay, bx, by, bow)
    local dx, dy = bx - ax, by - ay
    local len = sqrt(dx * dx + dy * dy)
    local nx, ny = -dy / max(len, 1) * bow, dx / max(len, 1) * bow
    for i = 0, floor(len) do
      local t = i / max(len, 1)
      if i % 5 < 3 then
        local b = 4 * t * (1 - t)
        local x, y = floor(ax + dx * t + nx * b + 0.5), floor(ay + dy * t + ny * b + 0.5)
        put(x, y, 150, 52, 30, 235); put(x + 1, y, 150, 52, 30, 235); put(x, y + 1, 150, 52, 30, 235); put(x + 1, y + 1, 150, 52, 30, 150)
      end
    end
  end
  for _, geo in ipairs(list) do
    for _, d in ipairs(geo.doors) do
      tick()
      local to = d.to and rooms[d.to]
      local x, y = S.at(geo.key, d.x, d.y)
      local D = { x = x, y = y, key = geo.key, zone = d.zone, to = d.to, side = d.side, gate = d.gate }
      if to and to.loadable ~= false and d.to ~= geo.key then
        local there = seen[d.to]
        local h = floor(d.to / 1000)
        D.new = not there
        if h ~= g then D.out = h; D.known = areas[h]
        elseif there then
          local og = R.geo(to)
          local e = og and P[d.to] and R.arrival(og, geo.key, d.back)
          local id = min(geo.key, d.to) .. ':' .. (geo.key < d.to and d.zone or e and e.zone or 0) .. ':' .. (geo.key < d.to and e and e.zone or d.zone)
          if e and not done[id] then
            done[id] = true
            local bx, by = S.at(d.to, e.x, e.y)
            local L = { a = geo.key, b = d.to, x, y, bx, by, bow = (d.side and e.side) and 0 or min(14, (abs(bx - x) + abs(by - y)) * 0.08) }
            S.links[#S.links + 1] = L
            trail(x, y, bx, by, L.bow)
          end
        end
        S.doors[#S.doors + 1] = D
      end
    end
    S.rooms[geo.key] = true
  end
  return S
end

-- ── the glow over the room you are in ── (its open space, once per room and scale)
local glow = {}
local function glow_of(S, geo)
  local id = geo.key .. '@' .. S.sc
  if glow.id == id then return glow.img end
  local sc, p = S.sc, S.P[geo.key]
  local bx, by = S.ox + p[1] * sc, S.oy + p[2] * sc
  local gx, gy = floor(bx + geo.x0 * sc), floor(by + geo.y0 * sc)
  local img = mod.image.new(max(1, floor((geo.x1 - geo.x0) * sc) + 1), max(1, floor((geo.y1 - geo.y0) * sc) + 1))
  for cy = geo.y0, geo.y1 - 1 do
    for cx = geo.x0, geo.x1 - 1 do
      if geo.vis[cy * geo.cols + cx] == 1 then
        for y = floor(by + cy * sc) - gy, floor(by + (cy + 1) * sc) - 1 - gy do
          for x = floor(bx + cx * sc) - gx, floor(bx + (cx + 1) * sc) - 1 - gx do img:set(x, y, 255, 206, 96, 150) end
        end
      end
    end
  end
  glow = { id = id, img = img, x = gx, y = gy }
  return img
end

-- ── keeping the sheet up to date ──
local painter, want
local function wanted(vw, nav, st)
  local g = floor(st.room / 1000)
  local seen, n = nav.visited()
  local id = vw .. ':' .. g .. ':' .. n
  return id, g, seen
end
function M.warm(vw, nav, st, ms)                    -- paint a slice; true = the sheet is what it should be
  local id, g, seen = wanted(vw, nav, st)
  if want ~= id then
    want = id
    painter = coroutine.create(build)
    slice_t0, slice = clock(), ms / 1000
    local ok, err = coroutine.resume(painter, vw, nav, g, seen)
    if not ok then error(err) end
  elseif painter then
    slice_t0, slice = clock(), ms / 1000
    local ok, err = coroutine.resume(painter)
    if not ok then error(err) end
  end
  if painter and coroutine.status(painter) == 'dead' then painter = nil end
  return painter == nil
end
function M.reset() want, painter, M.sheet, placed, glow = nil, nil, nil, {}, {} end

-- ── drawing ──
local function door_mark(gfx, x, y, r, g, b)
  gfx.fill(x - 3, y - 4, 7, 8, 60, 34, 16, 255)
  gfx.fill(x - 2, y - 3, 5, 7, r, g, b, 255)
end
local function star(gfx, x, y, s)
  for i = -s, s do
    local w = s - abs(i)
    gfx.fill(x - w - 1, y + i, 2 * w + 3, 1, 90, 50, 10, 255)
  end
  for i = -s + 1, s - 1 do
    local w = s - 1 - abs(i)
    gfx.fill(x - w, y + i, 2 * w + 1, 1, 250, 200, 40, 255)
  end
end
M.star = star

-- the names at the ways out of the area: beside the door, off the rooms' doors and each other
local function labels(gfx, S, nav, style)
  local out = { style = style }
  local by = {}
  for _, d in ipairs(S.doors) do
    if d.out and not d.shut then
      local text = (d.known or style == 'names') and nav.group_name(d.out)
      local id = d.out .. ':' .. floor(d.x / 60) .. ':' .. floor(d.y / 40)
      if text and not by[id] then
        by[id] = true
        local w = gfx.text(0, 0, text, { size = 12, face = 'Georgia', measure = true }) or 60
        local best, bc
        for _, c in ipairs({ { 0, -20 }, { 0, 8 }, { w / 2 + 10, -7 }, { -w / 2 - 10, -7 }, { w / 2 - 6, -20 }, { -w / 2 + 6, -20 }, { w / 2 - 6, 8 },
                             { -w / 2 + 6, 8 }, { 0, -34 }, { 0, 22 } }) do
          local x, y = d.x + c[1], d.y + c[2]
          local l, r, t, b = x - w / 2 - 2, x + w / 2 + 2, y, y + 14
          local cost = abs(c[1]) * 0.05 + abs(c[2]) * 0.1
          if l < 12 or r > S.vw - 12 or t < TOP - 8 or b > H - BOTTOM + 8 then cost = cost + 500 end
          for _, o in ipairs(S.doors) do if o ~= d and o.x > l - 4 and o.x < r + 4 and o.y > t - 4 and o.y < b + 4 then cost = cost + 40 end end
          for _, o in ipairs(out) do if l < o.r and r > o.l and t < o.b and b > o.t then cost = cost + 120 end end
          if not bc or cost < bc then bc = cost; best = { x = floor(x), y = floor(y), text = text, l = l, r = r, t = t, b = b, w = w } end
        end
        out[#out + 1] = best
      end
    end
  end
  return out
end

-- What changes seldom (the trails to follow, doors, marks, the names' slips) goes onto a copy of the sheet, made again when
-- `id` changes: a frame then costs two images and the few things that move.
local function face(gfx, S, nav, st, opt, id)
  if S.face and S.face.id == id then return S.face end
  local vw = S.vw
  local F = { id = id, img = S.face and S.face.img or mod.image.new(vw, H) }
  ffi.copy(F.img.px, S.img.px, vw * H * 4)
  local px = ffi.cast('uint32_t *', F.img.px)
  local C = {}
  function C.fill(x, y, w, h, r, g, b, a)
    x, y, w, h = floor(x), floor(y), floor(w), floor(h)
    local x0, x1 = max(0, x), min(vw, x + w) - 1
    if a >= 255 then
      local v = 0xff000000 + b * 65536 + g * 256 + r
      for yy = max(0, y), min(H, y + h) - 1 do local row = px + yy * vw for xx = x0, x1 do row[xx] = v end end
    else
      local t = a / 255
      for yy = max(0, y), min(H, y + h) - 1 do
        for xx = x0, x1 do
          local q = F.img.px + (yy * vw + xx) * 4
          q[0], q[1], q[2] = q[0] + (r - q[0]) * t, q[1] + (g - q[1]) * t, q[2] + (b - q[2]) * t
        end
      end
    end
  end
  local rooms = nav.rooms()
  -- the way to the objective: the trails to follow, a star where to go next
  if opt.map_objective then
    local s = nav.shown_step()
    local p = s and s.room and not (st.in_area and (st.level or 0) == 0) and nav.path_to(st.room, s.room)
    for i = 1, p and #p or 0 do
      local a, b = p[i], p[i + 1]
      if not S.rooms[a] then break end
      if not b then if s.x then F.goal = { S.at(a, s.x, s.y) } end break end
      if S.rooms[b] then
        for _, l in ipairs(S.links) do
          if (l.a == a and l.b == b) or (l.a == b and l.b == a) then
            local dx, dy = l[3] - l[1], l[4] - l[2]
            local len = max(1, sqrt(dx * dx + dy * dy))
            local n = max(1, floor(len / 6))
            for j = 0, n do
              local t = j / n
              local bw = 4 * t * (1 - t) * l.bow / len
              C.fill(floor(l[1] + dx * t - dy * bw) - 1, floor(l[2] + dy * t + dx * bw) - 1, 4, 4, 236, 170, 30, 255)
            end
            break
          end
        end
      else
        for _, d in ipairs(S.doors) do if d.key == a and d.to == b then F.goal = { d.x, d.y }; break end end
        break
      end
    end
  end
  local opened = nav.opened()                       -- (a gate still shut isn't a way yet: no mark, no "?")
  F.open = 0
  for _, d in ipairs(S.doors) do
    d.shut = d.gate and opened[d.gate]
    if d.new and not d.shut then F.open = F.open + 1 end
  end
  if opt.doors then
    for _, d in ipairs(S.doors) do
      if d.shut then elseif d.new then door_mark(C, d.x, d.y, 214, 84, 44) elseif d.out then door_mark(C, d.x, d.y, 250, 240, 200)
      else C.fill(d.x - 2, d.y - 2, 5, 5, 60, 34, 16, 255); C.fill(d.x - 1, d.y - 1, 3, 3, 250, 244, 224, 255) end
    end
  end
  -- chests (not the opened ones) and save statues of the rooms explored
  for k in pairs(S.rooms) do
    for _, m in ipairs(nav.R.geo(rooms[k]).marks) do
      if (m.kind == 'chest' and opt.chests and not opened[m.handle]) or (m.kind == 'statue' and opt.saves) then
        local x, y = S.at(k, m.x, m.y)
        local c = nav.MARK[m.kind]
        C.fill(x - 3, y - 3, 6, 6, 40, 24, 10, 255); C.fill(x - 2, y - 2, 4, 4, c[1], c[2], c[3], 255)
      end
    end
  end
  F.labels = opt.doors and labels(gfx, S, nav, opt.undiscovered) or {}
  for _, l in ipairs(F.labels) do C.fill(l.l, l.t, l.r - l.l, 15, 240, 226, 190, 190) end
  if F.goal then                                    -- the star: over the door; under it where a name is written there
    local x, y = F.goal[1], F.goal[2] - 14
    for _, l in ipairs(F.labels) do if x > l.l - 7 and x < l.r + 7 and y > l.t - 7 and y < l.b + 7 then y = F.goal[2] + 13 end end
    F.goal[2] = y
  end
  S.face = F
  return F
end

-- opt (init.lua options()): map_objective, map_hints, chests, saves, doors, undiscovered = 'names' (areas you have not been
-- to are named) | 'hide'; next = what the map key does next
function M.draw(gfx, vw, nav, st, now, opt)
  local ready = M.warm(vw, nav, st, 9)
  local S = M.sheet
  local cur = floor(st.room / 1000)
  local pulse = 0.5 + 0.5 * sin(now / 12)
  if not S or S.g ~= cur or S.vw ~= vw then
    if paper.w == vw then gfx.image(paper.img, 0, 0) else gfx.fill(0, 0, vw, H, 222, 203, 160, 255) end
    S = nil
  elseif not ready then gfx.image(S.img, 0, 0)
  else
    local s = opt.map_objective and nav.shown_step()
    local F = face(gfx, S, nav, st, opt, table.concat({ st.room, s and st.step_i or 0, s and st.level or 0, tostring(opt.map_objective), tostring(opt.doors),
      tostring(opt.chests), tostring(opt.saves), opt.undiscovered, nav.opened_count() }, ':'))
    gfx.image(F.img, 0, 0)
    local here = S.rooms[st.room] and nav.R.geo(nav.rooms()[st.room])
    if here then gfx.image(glow_of(S, here), glow.x, glow.y, { alpha = floor(70 + 110 * pulse) }) end
    if opt.doors then
      for _, d in ipairs(S.doors) do
        if d.new and not d.shut then gfx.text(d.x + 5, d.y - 12, '?', { size = 14, face = 'Georgia', r = 255, g = 236, b = 190 }) end
      end
      for _, l in ipairs(F.labels) do
        gfx.text(l.x, l.y + 1, l.text, { size = 12, face = 'Georgia', r = 64, g = 38, b = 20, outline = false, align = 'center' })
      end
    end
    if F.goal then star(gfx, F.goal[1], F.goal[2], 6 + (pulse > 0.5 and 1 or 0)) end
    if st.lead and here then                        -- you
      local x, y = S.at(st.room, st.lead.x + st.lead.w / 2, st.lead.y + st.lead.h)
      local p = pulse > 0.5 and 1 or 0
      gfx.fill(x - 4 - p, y - 17 - p, 9 + 2 * p, 9 + 2 * p, 60, 10, 10, 255)
      gfx.fill(x - 3 - p, y - 16 - p, 7 + 2 * p, 7 + 2 * p, 220, 40, 40, 255)
      gfx.fill(x, y - 8, 1, 8, 60, 10, 10, 255)
    end
  end
  -- the title, the keys, the bar
  local name = nav.group_name(cur)
  local tw = (gfx.text(0, 0, name, { size = 18, face = 'Georgia', measure = true }) or 160) + 36
  local cx = floor(vw / 2)
  gfx.fill(cx - floor(tw / 2) - 2, 12, tw + 4, 30, 70, 44, 24, 230)
  gfx.fill(cx - floor(tw / 2), 14, tw, 26, 236, 220, 180, 255)
  gfx.text(cx, 17, name, { size = 18, face = 'Georgia', r = 70, g = 40, b = 20, outline = false, align = 'center' })
  gfx.text(vw - 28, 22, nav.key_name(nav.map_key(), 'L3') .. ': ' .. (opt.next or 'close'),
    { size = 11, align = 'right', r = 90, g = 60, b = 30, outline = false, bold = false })
  local open = S and ready and S.face and S.face.open or 0
  nav.map_bar(vw, S and (S.n .. (S.n == 1 and ' room' or ' rooms') .. ' explored' .. (open > 0 and ('   ? ' .. open .. (open == 1 and ' way' or ' ways') .. ' not taken yet') or '')) or '', opt.map_hints)
end

return M
