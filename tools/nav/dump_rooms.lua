-- dump_rooms.lua — the room graph as numbers, for tools/nav/host.lua:  tools/sml lua RUN -f dump_rooms.lua -> rooms.txt
-- (sotes-mod-loader; any run in a scene; the JSON string it returns, decoded).  A line a room:
--   key data | gate to back ...           then "N group name" lines: the game's own area titles (nav loaded)
local lay, m = mod.game.roster.layout, mod.game.map.get()
local rd16, rdi = mod.mem.read_u16, mod.mem.read_i32
local out = {}
for i = 0, m.nareas - 1 do
  local r = m.areas + 4 + lay.area_size * i
  local t = { rdi(r), rd16(r + 0xc) }
  for z = 0, 19 do
    local e = r + lay.rec_exits + 12 * z
    if rd16(e) ~= 0 or rdi(e + 4) ~= 0 then t[#t + 1] = rd16(e); t[#t + 1] = rdi(e + 4); t[#t + 1] = rd16(e + 8) end
  end
  out[#out + 1] = table.concat(t, ' ')
end
for g, s in pairs(_G.nav and nav.names or {}) do out[#out + 1] = 'N ' .. g .. ' ' .. s end
return table.concat(out, '\n')
