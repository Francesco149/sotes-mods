-- nav — the Navigator: minimap, objective arrow + hint, area map, world map.   (loader api 1.16: mod.gfx.fill / image / text)
--
-- Where to go next comes from route.lua (generated from the full verified playthroughs: tools/nav/ in this repo):
-- an ordered list of steps, each with the story state that starts it and the place that ends it.  The player's own
-- story flags pick the step; the room graph (the game's own area table: map.rooms() exits) picks the door.
-- Room geometry (walls, doors, chests, statues) comes from the rooms' own map data (rooms.lua): nothing of the game ships
-- with this mod.  The maps: areamap.lua (the area you are in, as far as you explored it), worldmap.lua.
local game, gfx, cfg = mod.game, mod.gfx, mod.config
local ffi = require('ffi')
pcall(ffi.cdef, [[ short __stdcall GetAsyncKeyState(int vKey); ]])
pcall(ffi.cdef, [[ unsigned long __stdcall GetTickCount(void); ]])
local user32, kernel32 = ffi.load('user32'), ffi.load('kernel32')
local floor, min, max, abs, sqrt, atan2, cos, sin, pi =
  math.floor, math.min, math.max, math.abs, math.sqrt, math.atan2, math.cos, math.sin, math.pi

local function load_part(name)
  local f, err = loadfile(mod.dir .. name .. '.lua')
  if not f then mod.log('nav: ' .. name .. '.lua: ' .. tostring(err)) return nil end
  local ok, v = pcall(f, mod)
  if not ok then mod.log('nav: ' .. name .. '.lua: ' .. tostring(v)) return nil end
  return v
end
local ROUTE = load_part('route') or { steps = {}, edges = {} }
local WORLD = load_part('worldmap')
local AREA = load_part('areamap')
local R = load_part('rooms')

-- ── area names: retail's own title table (64-byte {id, name}) found by its first record ────────────────────
local names = {}
do
  local hex = ("Town of Tonkiness"):gsub(".", function(c) return ("%02X "):format(c:byte()) end)
  local a = mod.mem.scan(hex)
  if a then
    local base = a - 4
    while (mod.mem.read_i32(base - 64) or 0) >= 100 and (mod.mem.read_i32(base - 64) or 0) < 1000 do base = base - 64 end
    for i = 0, 255 do
      local id = mod.mem.read_i32(base + 64 * i)
      if not id or id < 100 or id >= 1000 then break end
      local s = mod.mem.read_cstr(base + 64 * i + 4, 60)
      if s and #s > 0 then names[id] = s end
    end
  end
end
local nav = { names = names, R = R, cfg = cfg }
_G.nav = nav                                   -- for agents (dev-server lua)

-- ── the settings as they apply ── (guidance off = a map-only Navigator, whatever the switches under it say)
local function on(k) return cfg.get(k) ~= false end
local function options()
  local guide = on('guidance')
  local und = cfg.get('undiscovered')
  return {
    guidance = guide,
    arrow = guide and on('arrow'), hint = guide and on('hint'), minimap_objective = guide and on('minimap_objective'),
    map_objective = guide and on('map_objective'), map_hints = guide and on('map_hints'),
    undiscovered = (und == 'show' or (und ~= 'hide' and guide)) and 'names' or 'hide',
    minimap = on('minimap'), chests = on('show_chests'), people = on('show_people'), saves = on('show_saves'), doors = on('show_doors'),
    area_map = on('area_map') and AREA ~= nil, world_map = on('world_map') and WORLD ~= nil,
  }
end
nav.options = options
nav.map_key = function() local k = cfg.get('map_key') or 77 return k >= 48 and k <= 90 and string.char(k) or 'Map key' end
local function hint_key() local k = cfg.get('hint_key') or 72 return k >= 48 and k <= 90 and string.char(k) or 'Hint key' end

-- ── the room graph: the area table's exits ────────────────────────────────────────────────────────────────
local rooms, groups = {}, {}                   -- key -> {key, map, data, exits}; group -> {keys}
local function load_rooms()
  local list = R and R.graph()
  if not list then return false end
  rooms, groups = list, {}
  for k in pairs(rooms) do
    local g = floor(k / 1000)
    groups[g] = groups[g] or {}
    table.insert(groups[g], k)
  end
  for _, g in pairs(groups) do table.sort(g) end
  return true
end
nav.group = function(g) return groups[g] or {} end
local observed = {}                            -- "a>b" = a door the playthroughs walked through
for _, e in ipairs(ROUTE.edges or {}) do observed[e[1] .. '>' .. e[2]] = true end

-- the areas the game shows no title for (the roads between places): our own short names (English editions)
local ROADS = { [225] = 'Road to the school', [235] = 'School east road', [245] = 'Mountain Cave depths',
  [260] = 'Crossroads west of Tonkiness', [265] = 'Lakeside road', [280] = 'Barness Hills',
  [340] = 'Road east of the school', [420] = 'Road north of Chartreux' }
nav.ROADS = ROADS
-- a name for any room: its area title, else ours, else "the road between A and B" from its group's neighbours
local function group_name(g)
  if names[g] then return names[g] end
  if ROADS[g] and next(names) then return ROADS[g] end
  local near = {}
  for _, k in ipairs(groups[g] or {}) do
    for _, e in ipairs((rooms[k] or {}).exits or {}) do
      local h = floor(e.to / 1000)
      if h ~= g and names[h] and not near[names[h]] then near[names[h]] = true; near[#near + 1] = names[h] end
    end
  end
  if #near >= 2 then return near[1] .. ' - ' .. near[2] .. ' road' end
  if #near == 1 then return 'Outskirts of ' .. near[1] end
  return 'Area ' .. g
end
nav.group_name = group_name

-- the cheapest way over the rooms: a walked door costs 1, a door the playthroughs never used 4 (often locked by the story).
-- Rooms wait in one list per cost (linear in rooms + doors), and the answers are kept: the guidance asks twice a second,
-- the world map every frame, and the graph never changes.
local paths, npaths = {}, 0                    -- "from>to" -> path | false
local function path_to(from, to)
  if from == to then return { from } end
  local id = from .. '>' .. to
  if paths[id] ~= nil then return paths[id] or nil end
  local dist, prev, at, last, found = { [from] = 0 }, {}, { [0] = { from } }, 0, false
  local c = 0
  while c <= last and not found do
    local l, i = at[c], 1
    while l and l[i] do
      local u = l[i]; i = i + 1
      if u == to then found = true break end
      local r = dist[u] == c and rooms[u]
      for _, e in ipairs(r and r.exits or {}) do
        local w = c + (observed[u .. '>' .. e.to] and 1 or 4)
        if rooms[e.to] and rooms[e.to].loadable ~= false and (not dist[e.to] or w < dist[e.to]) then
          dist[e.to], prev[e.to] = w, u
          at[w] = at[w] or {}
          table.insert(at[w], e.to)
          if w > last then last = w end
        end
      end
    end
    c = c + 1
  end
  local p, k = found and {} or false, found and to or nil
  while k do table.insert(p, 1, k); k = prev[k] end
  if npaths >= 64 then paths, npaths = {}, 0 end
  paths[id] = p; npaths = npaths + 1
  return p or nil
end
nav.path_to = path_to

-- ── the current room's geometry (its map data, parsed once per room: rooms.lua) ──
local CELL = 32
local function room_geo(key) return R and rooms[key] and R.geo(rooms[key]) end
nav.room_geo = room_geo

-- ── the objective: the route step the player's story state is at ──────────────────────────────────────────
local function flag_state()
  local ok, list = pcall(game.flags.story.list)
  local f = {}
  if ok and list then for _, e in ipairs(list) do local id = e.id or e[1]; if id then f[id] = e.v or e[2] end end end
  return f
end
local STORY = 100100101
-- a step is DONE when its `done` flags hold (all {id, value} pairs; value nil = any non-zero).  The current step =
-- the first not done (steps are in playthrough order; a later step done implies the earlier ones).
local function step_done(s, f)
  if s.story_after and (f[STORY] or 0) >= s.story_after then return true end
  if not s.done or #s.done == 0 then return false end
  for _, d in ipairs(s.done) do
    if d[1] == 'area' then                     -- {'area', room}: the room was visited (its area state)
      local ok, v = pcall(game.flags.area.get, d[2])
      if not ok or not v or v == 0 then return false end
      goto next
    end
    local v = f[d[1]] or 0
    if d[2] == nil then if v == 0 then return false end
    elseif d[3] == '>=' then if v < d[2] then return false end
    elseif v ~= d[2] then return false end
    ::next::
  end
  return true
end
local function current_step(f)
  local steps = ROUTE.steps
  for i = #steps, 1, -1 do
    if step_done(steps[i], f) then return steps[i + 1], i + 1 end
  end
  return steps[1], 1
end
nav.override = nil                             -- {room=, x=, y=, text=}: agents / testing

-- ── per-frame state ──────────────────────────────────────────────────────────────────────────────────────
local st = { room = nil, tick = 0 }
local function live_actors()                   -- the leader, and the people here (who can be talked to: they have a handle)
  local ok, list = pcall(game.actors.list)
  local lead, people = nil, {}
  for _, a in ipairs(ok and list or {}) do
    if a.leader then lead = a elseif not a.party and (a.handle or 0) ~= 0 then people[#people + 1] = a end
  end
  return lead, people
end

-- the rooms entered / the chests opened (the game's own save state): read again on a room change and now and then
local seen, nseen, seen_at, chests, chests_at = {}, 0, nil, {}, nil
nav.visited = function() return seen, nseen end
nav.opened = function() return chests end
nav.opened_count = function() local n = 0 for _ in pairs(chests) do n = n + 1 end return n end
local function read_progress(now, room_changed)
  if room_changed or not seen_at or now - seen_at > 120 then seen_at = now; seen, nseen = R.visited() end
  if room_changed or not chests_at or now - chests_at > 30 then chests_at = now; chests = R.opened() end
end

local function refresh(now)
  local mp = game.map.get()
  if not mp then st.room = nil return end
  if not next(rooms) then load_rooms() end
  if not R then st.room = nil return end
  local entered = st.room ~= mp.area
  if entered then st.room = mp.area; st.path = nil; st.step_at = nil end
  read_progress(now, entered)
  st.lead, st.people = live_actors()
  st.cam = game.camera.get()
  if not st.step_at or now - st.step_at > 30 then
    st.step_at = now
    local f = flag_state()
    local s, i = current_step(f)
    st.step, st.step_i = nav.override or s, i
    st.path = nil
  end
  local s = st.step
  if s ~= st.level_step then st.level_step, st.level = s, 0 end   -- a new step starts with the area only
  -- level 0 names a PLACE: a step whose target is a road (no area title) defers to the next named area the story
  -- heads for (up to 3 steps ahead) — "Next: Weathervane Tower", not the crossroads outside it
  st.area_step = s
  if s and s.room and not names[floor(s.room / 1000)] and st.step_i then
    for j = st.step_i, st.step_i + 3 do
      local n = ROUTE.steps[j]
      if n and n.room and names[floor(n.room / 1000)] then st.area_step = n break end
    end
  end
  if (st.level or 0) == 0 then s = st.area_step end
  st.target, st.door, st.next_room = nil, nil, nil
  if not s or not s.room then return end
  st.in_area = floor(s.room / 1000) == floor(st.room / 1000)
  if st.in_area and (st.level or 0) == 0 then return end      -- level 0: guidance stops at the area's doorstep
  if s.room == st.room then
    st.target = { x = s.x, y = s.y }
  else
    st.path = st.path or path_to(st.room, s.room)
    local nr = st.path and st.path[2]
    st.next_room = nr
    local g = room_geo(st.room)
    if nr and g and st.lead then
      local best, bd
      for _, d in ipairs(g.doors) do
        if d.to == nr then
          local dd = abs(d.x - st.lead.x) + abs(d.y - st.lead.y)
          if not bd or dd < bd then best, bd = d, dd end
        end
      end
      st.door = best
      if best then st.target = { x = best.x, y = best.y } end
    end
  end
end

-- ── drawing helpers ──────────────────────────────────────────────────────────────────────────────────────
local function view_w()
  local ok, i = pcall(gfx.info)
  return ok and i and i.view_w or 640
end

-- arrow sprites: 32 directions, painted once (gold body, dark outline, soft shadow)
local ARROWS = {}
do
  local S = 30
  for k = 0, 31 do
    local a = k * 2 * pi / 32
    local img = mod.image.new(S, S)
    local ca, sa = cos(a), sin(a)
    for y = 0, S - 1 do
      for x = 0, S - 1 do
        -- rotate the pixel back into the arrow's frame (pointing +x)
        local px, py = x - S / 2 + 0.5, y - S / 2 + 0.5
        local u, v = px * ca + py * sa, -px * sa + py * ca
        local function inside(u, v, grow)
          -- head: triangle u in [2, 13], |v| <= (13 - u) * 0.85; shaft: u in [-11, 3], |v| <= 3.2
          if u >= 1 - grow and u <= 13 + grow and abs(v) <= (13 - u) * 0.85 + grow then return true end
          if u >= -11 - grow and u <= 3 and abs(v) <= 3.2 + grow then return true end
          return false
        end
        if inside(u, v, 0) then
          local t = (v + 8) / 16                 -- light from above-left: a painted gradient
          img:set(x, y, floor(255 - 30 * t), floor(214 - 60 * t), floor(90 - 50 * t), 255)
        elseif inside(u, v, 1.6) then
          img:set(x, y, 58, 34, 14, 235)
        elseif inside(u - 1.5, v - 1.5, 2.5) then
          img:set(x, y, 0, 0, 0, 70)
        end
      end
    end
    ARROWS[k] = img
  end
end
local function arrow_at(x, y, ang)
  local k = floor((ang / (2 * pi)) * 32 + 0.5) % 32
  gfx.image(ARROWS[k], floor(x - 15), floor(y - 15))
end

-- the room's minimap image, painted once per room at `sc` px per cell
local mm_cache = {}
local function minimap_image(key, g, sc)
  local id = key .. '@' .. sc
  if mm_cache[id] then return mm_cache[id] end
  local W, H = g.cols * sc, g.rows * sc
  local img = mod.image.new(W, H)
  local cols = g.cols
  for cy = 0, g.rows - 1 do
    for cx = 0, cols - 1 do
      local s = g.kind[cy * cols + cx]
      if s ~= 0 then
        local above = cy > 0 and g.kind[(cy - 1) * cols + cx] ~= 0
        local r, gg, b = 96, 70, 46
        if s == 2 then r, gg, b = 150, 120, 80 end
        for yy = 0, sc - 1 do
          for xx = 0, sc - 1 do
            local rr, g2, bb = r, gg, b
            if not above and yy == 0 then rr, g2, bb = 150, 182, 96 end   -- a grassy top edge
            local n = ((cx * 7 + cy * 13 + xx * 3 + yy * 5) % 9) - 4         -- a little paint grain
            img:set(cx * sc + xx, cy * sc + yy, rr + n * 2, g2 + n * 2, bb + n, s == 2 and 200 or 235)
          end
        end
      end
    end
  end
  mm_cache[id] = img
  return img
end

local function frame_box(x, y, w, h, op)
  gfx.fill(x - 3, y - 3, w + 6, h + 6, 58, 36, 18, floor(210 * op))        -- dark wood rim
  gfx.fill(x - 1, y - 1, w + 2, h + 2, 196, 160, 104, floor(230 * op))     -- light inner line
  gfx.fill(x, y, w, h, 238, 222, 186, floor(175 * op))                     -- parchment
end

local MARK = { door = { 250, 250, 240 }, person = { 70, 120, 220 }, chest = { 230, 180, 40 }, statue = { 80, 210, 220 } }
nav.MARK = MARK

-- where the minimap sits: {right side, bottom, the distance from that edge: past what the game draws in that corner (the
-- party's bars, the F1-F6 icons, the money)}; the hint line goes with it (above it at the bottom)
local CORNERS = { ['top-right'] = { 1, 0, 10 }, ['top-left'] = { 0, 0, 104 }, ['bottom-right'] = { 1, 1, 46 }, ['bottom-left'] = { 0, 1, 72 } }
local function corner() return CORNERS[cfg.get('minimap_pos') or ''] or CORNERS['top-right'] end

local function draw_minimap(vw, now, opt)
  local g = room_geo(st.room)
  if not g then return nil end
  local BW, BH = cfg.get('minimap_w') or 176, cfg.get('minimap_h') or 84
  local op = max(0.1, min(1, (cfg.get('minimap_opacity') or 100) / 100))
  local sc = max(2, min(4, floor(min(BW / g.cols, BH / g.rows))))
  local img = minimap_image(st.room, g, sc)
  local w, h = min(BW, img.w), min(BH, img.h)
  local at = corner()
  local bx, by = at[1] == 1 and vw - w - 10 or 10, at[2] == 1 and 480 - h - at[3] or at[3]
  -- scroll the window so the leader stays in it
  local ox, oy = 0, 0
  if st.lead then
    local lx, ly = (st.lead.x + st.lead.w / 2) / 100 / CELL * sc, (st.lead.y + st.lead.h / 2) / 100 / CELL * sc
    ox = max(0, min(img.w - w, floor(lx - w / 2)))
    oy = max(0, min(img.h - h, floor(ly - h / 2)))
  end
  frame_box(bx, by, w, h, op)
  gfx.image(img, bx, by, { sx = ox, sy = oy, w = w, h = h, alpha = floor(255 * op) })
  local function plot(wx, wy, r, gg, b, s)
    local px, py = floor(wx / 100 / CELL * sc) - ox, floor(wy / 100 / CELL * sc) - oy
    if px < 0 or py < 0 or px >= w or py >= h then return end
    gfx.fill(bx + px - floor(s / 2) - 1, by + py - floor(s / 2) - 1, s + 2, s + 2, 30, 20, 10, floor(220 * op))
    gfx.fill(bx + px - floor(s / 2), by + py - floor(s / 2), s, s, r, gg, b, floor(255 * op))
  end
  for _, m in ipairs(g.marks) do
    if (m.kind == 'chest' and opt.chests and not chests[m.handle]) or (m.kind == 'statue' and opt.saves) then
      local c = MARK[m.kind]; plot(m.x, m.y, c[1], c[2], c[3], 3)
    end
  end
  if opt.people then
    local c = MARK.person
    for _, a in ipairs(st.people or {}) do plot(a.x + a.w / 2, a.y + a.h / 2, c[1], c[2], c[3], 3) end
  end
  if opt.doors then for _, d in ipairs(g.doors) do if (d ~= st.door or not opt.minimap_objective) and not chests[d.gate or 0] then plot(d.x, d.y, 250, 250, 240, 4) end end end
  if opt.minimap_objective then
    local pulse = (now % 40) < 20
    if st.door then plot(st.door.x, st.door.y, 255, pulse and 200 or 120, 40, 6)
    elseif st.target then plot(st.target.x, st.target.y, 255, pulse and 80 or 40, 40, 6) end
  end
  if st.lead then plot(st.lead.x + st.lead.w / 2, st.lead.y + st.lead.h / 2, 255, 255, 255, 4) end
  return { x = bx, y = by, w = w, h = h }
end

local function draw_arrow(vw, now)
  local t, c, l = st.target, st.cam, st.lead
  if not (t and c and l) then return end
  local sx, sy = (t.x - c.left) / 100, (t.y - c.top) / 100
  local bob = sin(now / 7) * 3
  if sx >= 16 and sx <= vw - 16 and sy >= 40 and sy <= 464 then
    arrow_at(sx, sy - 40 + bob, pi / 2)                        -- on screen: point down at it
  else
    local px, py = (l.x + l.w / 2 - c.left) / 100, (l.y + l.h / 2 - c.top) / 100
    local a = atan2(sy - py, sx - px)
    local R = 64
    local ax, ay = px + cos(a) * R, py + sin(a) * R
    ax, ay = max(18, min(vw - 18, ax)), max(18, min(462, ay))
    arrow_at(ax + cos(a) * bob, ay + sin(a) * bob, a)
  end
end

-- the hint lines for the current level: {main, sub, key hint}
--   0: the area only ("Next: Barness Village");  1: the goal (no solutions) + the route;  2: the detail (solution)
-- the pad (the Steam Deck has no keyboard): View = H (hints), L3 = M (world map) — buttons the SE leaves unbound.
-- mod.input.gamepad() is loader API 1.17 (XInput); older loaders: keyboard only.
local pad_was = 0
local pad_used = false
local function pad_edges()
  local gp = mod.input and mod.input.gamepad and mod.input.gamepad()
  if not gp then return 0 end
  local b = gp.buttons or 0
  local e = bit.band(b, bit.bnot(pad_was))
  pad_was = b
  if b ~= 0 then pad_used = true end
  return e
end
local PAD_HINT, PAD_MAP = 0x20, 0x40   -- XInput BACK (View), LS (L3)
local function key_name(k, pad) if pad_used then return pad end return k end
nav.key_name = key_name

local function hint_lines()
  local lv = st.level or 0
  local s = lv == 0 and st.area_step or st.step
  if not s or not s.room then return nil end
  local cg, tg = floor(st.room / 1000), floor(s.room / 1000)
  local area = group_name(tg)
  local main, sub, keyh
  if lv == 0 then
    main = st.in_area and ('Next: here in ' .. area) or ('Next: ' .. area)
    keyh = key_name(hint_key(), 'View') .. ': hint'
  else
    main = (lv >= 2 and s.detail) or s.text
    if not main or main == '' then main = st.in_area and ('Keep going through ' .. area) or ('Go to ' .. area) end
    if tg ~= cg then
      sub = 'Head for ' .. area
      local ng = st.next_room and floor(st.next_room / 1000)
      if ng and ng ~= cg and ng ~= tg then sub = sub .. ' (via ' .. group_name(ng) .. ')' end
    elseif st.next_room and st.next_room ~= s.room then
      sub = 'Keep going: ' .. (#(st.path or {}) - 1) .. ' rooms ahead'
    elseif st.next_room then
      sub = 'Through the door'
    end
    if lv == 1 and s.detail then keyh = key_name(hint_key(), 'View') .. ': solution' elseif lv >= 1 then keyh = key_name(hint_key(), 'View') .. ': hide hints' end
  end
  return main, sub, keyh
end
nav.hint_lines = hint_lines
nav.shown_step = function() return ((st.level or 0) == 0 and st.area_step) or st.step end

-- word-wrap to `w` px with the hint font
local function wrap(txt, w, size)
  local lines, cur = {}, ''
  for word in txt:gmatch('%S+') do
    local try = cur == '' and word or (cur .. ' ' .. word)
    if cur ~= '' and (gfx.text(0, 0, try, { size = size, measure = true }) or 0) > w then
      lines[#lines + 1] = cur; cur = word
    else cur = try end
  end
  if cur ~= '' then lines[#lines + 1] = cur end
  return lines
end
nav.wrap = wrap

-- the hint: under the minimap, above it when that sits at the bottom; at the same side of the view
local function draw_hint(box, vw)
  local main, sub, keyh = hint_lines()
  if not main then return end
  local at = corner()
  local edge = at[1] == 1 and (box and box.x + box.w or vw - 10) or (box and box.x or 10)
  local rows = {}
  local function add(lines, size, gap, r, g, b, bold, alpha)
    for i, ln in ipairs(lines) do rows[#rows + 1] = { ln, size, i == 1 and gap or 0, r, g, b, bold, alpha } end
  end
  add(wrap(main, 324, 13), 13, 0, 255, 236, 170, true, 150)
  if sub then add({ sub }, 12, 1, 230, 220, 200, false, 120) end
  if keyh then add({ keyh }, 11, 1, 200, 190, 160, false, 100) end
  local total = 0
  for _, l in ipairs(rows) do total = total + l[3] + l[2] + 5 end
  local y = at[2] == 1 and (box and box.y - 6 or 480 - at[3]) - total or (box and box.y + box.h + 6 or at[3])
  for _, l in ipairs(rows) do
    local tw = gfx.text(0, 0, l[1], { size = l[2], bold = l[7], measure = true }) or 0
    local x = at[1] == 1 and edge - tw - 8 or edge
    y = y + l[3]
    gfx.fill(x, y, tw + 8, l[2] + 5, 30, 20, 10, l[8])
    gfx.text(x + 4, y + 2, l[1], { size = l[2], bold = l[7], r = l[4], g = l[5], b = l[6] })
    y = y + l[2] + 5
  end
end

-- the bar under both maps: where you are, a note at the right, the hint lines when they are wanted
nav.map_bar = function(vw, note, with_hints)
  local ox = floor((vw - 640) / 2)
  local lines, keyh = {}, nil
  if with_hints then
    local main, _, k = hint_lines()
    if main then
      local s = nav.shown_step()
      local goal, cur = s and s.room and floor(s.room / 1000), floor(st.room / 1000)
      if (st.level or 0) > 0 then main = 'Next: ' .. ((goal and goal ~= cur) and (group_name(goal) .. ' - ') or '') .. main end
      lines, keyh = wrap(main, 570, 13), k
    end
  end
  local bh = 24 + 19 * #lines
  local bx = 20                                    -- (the wide sheet: the bar spans it, the text stays over the middle)
  gfx.fill(bx, 468 - bh, vw - 2 * bx, bh, 30, 20, 10, 170)
  gfx.text(ox + 30, 472 - bh, 'You are in: ' .. group_name(floor(st.room / 1000)), { size = 13, r = 255, g = 236, b = 170 })
  for i, ln in ipairs(lines) do gfx.text(ox + 30, 472 - bh + 19 * i, ln, { size = 13, r = 255, g = 214, b = 120 }) end
  note = (note or '') .. ((note or '') ~= '' and keyh and '      ' or '') .. (keyh or '')
  if note ~= '' then gfx.text(ox + 612, 472 - bh, note, { size = 11, align = 'right', r = 200, g = 190, b = 160, bold = false }) end
end

-- ── the map key: closed -> the area -> the world -> closed (the ones switched on) ─────────────────────────────────────────────────────────────────────────────────
local map_open = nil                           -- nil | 'area' | 'world'
local keys_was = {}
local function key_edge(k)
  local down = bit.band(user32.GetAsyncKeyState(k), 0x8000) ~= 0
  local edge = down and not keys_was[k]
  keys_was[k] = down
  return edge
end
local function more_hints()                    -- H: area -> goal -> solution (if any) -> area
  local s = st.step
  local lv = (st.level or 0) + 1
  if lv > 2 or (lv == 2 and not (s and s.detail)) then lv = 0 end
  st.level = lv
  st.step_at = nil                             -- recompute the guidance now
end
nav.more_hints = more_hints
local function next_map(cur, opt)
  if cur == nil and opt.area_map then return 'area' end
  if cur ~= 'world' and opt.world_map then return 'world' end
  return nil
end
nav.toggle_map = function(to) if to == nil then map_open = next_map(map_open, options()) else map_open = to or nil end return map_open end

-- ── the frame ────────────────────────────────────────────────────────────────────────────────────────────
local frame_n = 0
-- the world ticks (60 a second) only in free roam: no tick for 60 ms = a menu, the pause screen or a room change is up,
-- and the overlay would lie on top of it.  No tick seen yet (the hook isn't there on this build) = don't hide.
local ticks, ticks_seen, tick_ms = 0, 0, nil
if game.script and game.script.on_tick then pcall(game.script.on_tick, function() ticks = ticks + 1 end) end
local function roaming()
  local now = tonumber(kernel32.GetTickCount())
  if ticks ~= ticks_seen then ticks_seen, tick_ms = ticks, now end
  return tick_ms == nil or (now - tick_ms) % 4294967296 < 60
end
mod.on_frame(function()
  frame_n = frame_n + 1
  local ok, err = pcall(function()
    local pe, roam = pad_edges(), roaming()
    local opt = options()
    if key_edge(cfg.get('map_key') or 77) or bit.band(pe, PAD_MAP) ~= 0 then map_open = next_map(map_open, opt) end
    local hints_up = opt.hint or opt.arrow or (map_open and (opt.map_hints or opt.map_objective))
    if (key_edge(cfg.get('hint_key') or 72) or bit.band(pe, PAD_HINT) ~= 0) and hints_up and st.room and roam and not game.map.event() then more_hints() end
    if frame_n % 2 == 0 or not st.room then refresh(frame_n) end
    if not st.room then return end
    local vw = view_w()
    if not map_open and frame_n > 120 then       -- paint the maps ahead, a slice a frame: this area's, then the world's
      if not opt.area_map or AREA.warm(vw, nav, st, 2) then
        if opt.world_map and WORLD.warm then WORLD.warm(vw) end
      end
    end
    if map_open == 'area' and AREA then
      opt.next = opt.world_map and 'world map' or 'close'
      AREA.draw(gfx, vw, nav, st, frame_n, opt)
      return
    elseif map_open == 'world' and WORLD then
      WORLD.draw(gfx, vw, nav, st, frame_n, opt)
      return
    end
    if not roam or game.map.event() then return end
    local box
    if opt.minimap then box = draw_minimap(vw, frame_n, opt) end
    if opt.arrow then draw_arrow(vw, frame_n) end
    if opt.hint then draw_hint(box, vw) end
  end)
  if not ok then
    nav.errors = (nav.errors or 0) + 1
    nav.last_error = tostring(err)
    if nav.errors % 600 == 1 then mod.log('nav: ' .. tostring(err)) end
  end
end)

nav.state = st
nav.route = ROUTE
nav.rooms = function() return rooms end
nav.area, nav.world = AREA, WORLD
nav.map_state = function() return map_open or 'closed' end
load_part('settings')                          -- the pages in the game's own Options (Special Edition)
mod.log(('nav: %d route steps, %d area names'):format(#ROUTE.steps, (function() local n = 0 for _ in pairs(names) do n = n + 1 end return n end)()))
