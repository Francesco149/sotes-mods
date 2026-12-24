-- host.lua — the nav mod's modules outside the game (LuaJIT on the desktop), on data dumped to a scratch folder:
--   DIR/rooms.txt   tools/nav/dump_rooms.lua's output          DIR/maps/<id>   the room maps (gen_tiles.py --maps)
-- local H = dofile('tools/nav/host.lua')(DIR) -> { mod, R (rooms.lua), rooms, groups, names, load(name) }
local here = debug.getinfo(1, 'S').source:match('^@(.*/)') or './'
return function(DIR)
  local rooms, groups, names = {}, {}, {}
  local function read(p) local f = io.open(p, 'rb') if not f then return nil end local s = f:read('*a') f:close() return s end
  for line in assert(io.open(DIR .. '/rooms.txt')):lines() do
    local g, s = line:match('^N (%d+) (.+)')
    if g then names[tonumber(g)] = s
    else
      local v = {}
      for n in line:gmatch('%-?%d+') do v[#v + 1] = tonumber(n) end
      local r = { key = v[1], data = v[2], exits = {} }
      for i = 3, #v, 3 do r.exits[#r.exits + 1] = { gate = v[i], to = v[i + 1], back = v[i + 2] } end
      r.loadable = read(DIR .. '/maps/' .. r.data) ~= nil
      rooms[r.key] = r
      local a = math.floor(r.key / 1000)
      groups[a] = groups[a] or {}
      table.insert(groups[a], r.key)
    end
  end
  for _, k in pairs(groups) do table.sort(k) end
  local mod = { dir = here .. '../../mods/nav/', log = print, game = { maps = { bytes = function(id) return read(DIR .. '/maps/' .. id) end } } }
  local H = { mod = mod, rooms = rooms, groups = groups, names = names }
  function H.load(name) return assert(loadfile(mod.dir .. name .. '.lua'))(mod) end
  H.R = H.load('rooms')
  return H
end
