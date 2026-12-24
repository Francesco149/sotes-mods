-- check_terrain.lua — the current room's terrain as mods/nav/rooms.lua derives it vs the game's live collision grid.
--   tools/sml lua RUN -f check_terrain.lua      (sotes-mod-loader; a run with --mods nav, in a scene)
-- live grid: *(world + 0x1048), 16 B a cell {u16 class, .., u32 slope +8} at +0x140030, column-major, 0x80 a column
local R = _G.nav.R
local here = mod.game.map.get().area
local g = R.geo(_G.nav.rooms()[here])
local w = mod.game.roster.world().world
local grid = mod.mem.read_u32(w + 0x1048)
local cols, rows = mod.mem.read_i32(grid + 0x2c1030), mod.mem.read_i32(grid + 0x2c1034)
if not g then return { room = here, err = 'no geometry' } end
if g.cols ~= cols or g.rows ~= rows then return { room = here, err = ('size %dx%d vs live %dx%d'):format(g.cols, g.rows, cols, rows) } end
local ffi = require('ffi')
local blob = mod.mem.read_bytes(grid + 0x140030, cols * 0x80 * 0x10)
local bad, solid, first = 0, 0, nil
for c = 0, cols - 1 do
  for r = 0, rows - 1 do
    local p = ffi.cast('const uint8_t *', blob) + (c * 0x80 + r) * 0x10
    local cls, slope = ffi.cast('const uint16_t *', p)[0], ffi.cast('const uint32_t *', p)[2]
    local live = slope ~= 0 and 3 or cls == 10 and 1 or cls ~= 0 and 2 or 0
    local k = g.kind[r * cols + c]
    if k == 4 then k = 3 end
    if live ~= 0 then solid = solid + 1 end
    if live ~= k then bad = bad + 1; first = first or ('%d,%d ours %d live %d (class %d)'):format(c, r, k, live, cls) end
  end
end
return { room = here, cells = cols * rows, solid = solid, bad = bad, first = first }
