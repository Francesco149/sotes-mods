-- gen_layout.lua — where each room sits on its area's map -> mods/nav/areas.lua.   luajit gen_layout.lua DIR [group ...]
-- (DIR: tools/nav/host.lua.)  The game has no such map, so the layout is ours: rooms at their true size, doors that join
-- close together, a walk-in exit beside the room it leads to at the same height, no room over another, no link through a
-- third room, the whole as compact as the screen likes it.  Simulated annealing, a fixed seed: the same input, the same map.
local DIR = arg[1]
local here = debug.getinfo(1, 'S').source:match('^@(.*/)') or './'
local H = dofile(here .. 'host.lua')(DIR)
local R = H.R
local floor, abs, max, min, sqrt, random, exp = math.floor, math.abs, math.max, math.min, math.sqrt, math.random, math.exp
local PAD, GAP, ASPECT = 3, 4, 1.75

local function setup(g)
  local N, id = {}, {}
  for _, k in ipairs(H.groups[g]) do
    local geo = R.geo(H.rooms[k])
    if geo then R.reach(geo); N[#N + 1] = { key = k, g = geo, x0 = geo.x0, y0 = geo.y0, x1 = geo.x1, y1 = geo.y1 }; id[k] = #N end
  end
  local L, seen = {}, {}
  for a, n in ipairs(N) do
    for _, d in ipairs(n.g.doors) do
      local b = d.to and id[d.to]
      local e = b and b ~= a and R.arrival(N[b].g, n.key, d.back)
      if e then
        local ka, kb = n.key .. ':' .. d.zone, N[b].key .. ':' .. e.zone
        if not seen[ka .. kb] then
          seen[ka .. kb], seen[kb .. ka] = true, true
          local l = { a = a, b = b, ax = d.x / 3200, ay = d.y / 3200, bx = e.x / 3200, by = e.y / 3200 }
          if d.side and e.side and d.side ~= e.side then l.side = d.side end
          L[#L + 1] = l
        end
      end
    end
  end
  return N, L
end

local function inside(px, py, qx, qy, x0, y0, x1, y1)      -- the length of a segment inside a box (slabs)
  if max(px, qx) <= x0 or min(px, qx) >= x1 or max(py, qy) <= y0 or min(py, qy) >= y1 then return 0 end
  local dx, dy = qx - px, qy - py
  if dx == 0 then dx = 1e-6 end
  if dy == 0 then dy = 1e-6 end
  local a, b, c, d = (x0 - px) / dx, (x1 - px) / dx, (y0 - py) / dy, (y1 - py) / dy
  local t0, t1 = max(0, max(min(a, b), min(c, d))), min(1, min(max(a, b), max(c, d)))
  return t1 > t0 and (t1 - t0) * sqrt(dx * dx + dy * dy) or 0
end
local function side_of(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
local function crosses(a, b, c, d, e, f, g, h)              -- do the segments (a,b)-(c,d) and (e,f)-(g,h) cross
  return side_of(a, b, c, d, e, f) * side_of(a, b, c, d, g, h) < 0 and side_of(e, f, g, h, a, b) * side_of(e, f, g, h, c, d) < 0
end

-- (flat arrays: this runs millions of times)
local function flat(N, L)
  local ffi = require('ffi')
  local B, D = ffi.new('double[?]', 4 * #N + 4), ffi.new('double[?]', 7 * #L + 7)
  for i, n in ipairs(N) do B[4 * i], B[4 * i + 1], B[4 * i + 2], B[4 * i + 3] = n.x0, n.y0, n.x1, n.y1 end
  for i, l in ipairs(L) do
    local o = 7 * i
    D[o], D[o + 1], D[o + 2], D[o + 3], D[o + 4], D[o + 5], D[o + 6] = l.a, l.b, l.ax, l.ay, l.bx, l.by, l.side or 0
  end
  return B, D, ffi.new('double[?]', #N + 1), ffi.new('double[?]', #N + 1)
end
local function cost(N, L, X, Y, hard)
  local B, D, nn, nl = N.B, N.D, #N, #L
  local c = 0
  local bx0, by0, bx1, by1 = 1e9, 1e9, -1e9, -1e9
  for i = 1, nn do
    local x0, y0, x1, y1 = X[i] + B[4 * i], Y[i] + B[4 * i + 1], X[i] + B[4 * i + 2], Y[i] + B[4 * i + 3]
    bx0, by0, bx1, by1 = min(bx0, x0), min(by0, y0), max(bx1, x1), max(by1, y1)
    for j = i + 1, nn do
      local ox = min(x1, X[j] + B[4 * j + 2]) - max(x0, X[j] + B[4 * j]) + PAD
      local oy = min(y1, Y[j] + B[4 * j + 3]) - max(y0, Y[j] + B[4 * j + 1]) + PAD
      if ox > 0 and oy > 0 then c = c + hard * (4 + min(ox, oy) * 2 + sqrt(ox * oy)) end
    end
  end
  for i = 1, nl do
    local o = 7 * i
    local a, b, side = D[o], D[o + 1], D[o + 6]
    local px, py, qx, qy = X[a] + D[o + 2], Y[a] + D[o + 3], X[b] + D[o + 4], Y[b] + D[o + 5]
    if side ~= 0 then
      local dx = (qx - px) * side
      c = c + 2.5 * abs(qy - py) + (dx < 0 and 20 - 3 * dx or 1.2 * abs(dx - GAP))
    else c = c + sqrt((qx - px) * (qx - px) + (qy - py) * (qy - py)) end
    for j = 1, nn do
      if j ~= a and j ~= b then
        c = c + 2 * inside(px, py, qx, qy, X[j] + B[4 * j], Y[j] + B[4 * j + 1], X[j] + B[4 * j + 2], Y[j] + B[4 * j + 3])
      end
    end
    for j = i + 1, nl do
      local q = 7 * j
      local ma, mb = D[q], D[q + 1]
      if crosses(px, py, qx, qy, X[ma] + D[q + 2], Y[ma] + D[q + 3], X[mb] + D[q + 4], Y[mb] + D[q + 5]) then c = c + 15 end
    end
  end
  local w, h = (bx1 - bx0) / ASPECT, by1 - by0
  return c + max(w, h) * (1 + 0.22 * nn) + min(w, h) * 0.6, bx1 - bx0, by1 - by0
end

local function solve(N, L, iters)
  local n = #N
  local _, _, X, Y = flat(N, L)
  for i = 1, n do X[i], Y[i] = random(-150, 150), random(-80, 80) end
  if n == 1 then return X, Y, 0 end
  local cur = cost(N, L, X, Y, 0.2)
  local best, BX, BY = 1e18, {}, {}
  local adj = {}
  for i = 1, n do adj[i] = {} end
  for _, l in ipairs(L) do table.insert(adj[l.a], { l, l.b, false }); table.insert(adj[l.b], { l, l.a, true }) end
  for it = 1, iters do
    local f = it / iters
    local T, hard = 60 * (1 - f) ^ 3 + 0.05, 0.2 + 6 * f
    if it % 2000 == 0 then cur = cost(N, L, X, Y, hard) end
    local i, r = random(n), random()
    local moved, ox, oy = { i }, nil, nil
    local dx, dy
    if r < 0.45 or #adj[i] == 0 then
      local s = 2 + floor(40 * (1 - f))
      dx, dy = random(-s, s), random(-s, s)
    else                                         -- to where one of its doors would like it, alone or with all behind it
      local e = adj[i][random(#adj[i])]
      local l, o, flip = e[1], e[2], e[3]
      local mx, my, ex, ey, side = l.ax, l.ay, l.bx, l.by, l.side
      if flip then mx, my, ex, ey, side = l.bx, l.by, l.ax, l.ay, side and -side end
      local tx, ty = X[o] + ex - mx, Y[o] + ey - my
      if side then tx = tx - side * GAP else tx, ty = tx + random(-30, 30), ty + random(-24, 24) end
      dx, dy = floor(tx - X[i] + 0.5), floor(ty - Y[i] + 0.5)
      if r > 0.75 then
        local seen, q = { [i] = true, [o] = true }, { i }
        while #q > 0 do
          local u = table.remove(q)
          for _, a in ipairs(adj[u]) do if not seen[a[2]] then seen[a[2]] = true; q[#q + 1] = a[2]; moved[#moved + 1] = a[2] end end
        end
      end
    end
    for _, k in ipairs(moved) do X[k], Y[k] = X[k] + dx, Y[k] + dy end
    local c = cost(N, L, X, Y, hard)
    if c <= cur or random() < exp((cur - c) / T) then
      cur = c
      if f > 0.9 and c < best then
        local h = cost(N, L, X, Y, 8)
        if h < best then best = h; for k = 1, n do BX[k], BY[k] = X[k], Y[k] end end
      end
    else for _, k in ipairs(moved) do X[k], Y[k] = X[k] - dx, Y[k] - dy end end
  end
  return BX, BY, best
end

-- the big areas get more tries, from the seed that did best of a few
local TUNED = { [250] = 1, [400] = 1, [450] = 3 }
local want = {}
for i = 2, #arg do want[tonumber(arg[i])] = true end
local gs = {}
for g in pairs(H.groups) do if g < 990 and (not next(want) or want[g]) then gs[#gs + 1] = g end end
table.sort(gs)
local out = {}
for _, g in ipairs(gs) do
  local N, L = setup(g)
  N.B, N.D = flat(N, L)
  if #N > 0 then
    math.randomseed(TUNED[g] or g)
    local best, X, Y = 1e18, nil, nil
    for _ = 1, (#N < 2 and 1 or TUNED[g] and 30 or 6) do
      local x, y, c = solve(N, L, 40000 + 6000 * #N)
      if c < best or not X then best, X, Y = c, x, y end
    end
    local mx, my = 1e9, 1e9
    for i, n in ipairs(N) do mx, my = min(mx, X[i] + n.x0), min(my, Y[i] + n.y0) end
    local t = {}
    for i, n in ipairs(N) do t[i] = ('%d %d %d'):format(n.key % 1000, X[i] - mx, Y[i] - my) end
    out[#out + 1] = ('  [%d] = "%s",'):format(g, table.concat(t, ', '))
    local _, w, h = cost(N, L, X, Y, 8)
    io.stderr:write(('%d: %d rooms %d links  %d x %d cells  cost %.0f\n'):format(g, #N, #L, w, h, best))
  end
end
print('-- areas.lua — where each room sits on its area\'s map: area -> "room x y, ..." (room = key % 1000; cells of 32 px).')
print('-- Our own layout, from the game\'s doors: generated by tools/nav/gen_layout.lua.  Facts only, nothing of the game\'s data.')
print('return {')
print(table.concat(out, '\n'))
print('}')
