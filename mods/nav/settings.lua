-- settings.lua — the Navigator's two pages in the game's own Options (Special Edition; the launcher shows the same
-- settings for every edition).  Values live in mod.config (mod.toml's [config.*]); a change shows on Save and Exit.
local mod = ...
local cfg = mod.config
local native = mod.ui and mod.ui.native
if not (native and native.page) then return end

local ONOFF = { 'On', 'Off' }
local function guide() return cfg.get('guidance') ~= false end
local function switch(key, label, help, enabled)
  return { label = label, labels = ONOFF, default = 1, help = help, enabled = enabled,
    get = function() return cfg.get(key) ~= false and 1 or 2 end, set = function(i) cfg.set(key, i == 1) end }
end
-- a row over a list of {value, label}; a value that is not in the list (typed in the launcher) stays as it is until changed
local function choice(key, label, list, default, help, enabled)
  local labels = {}
  for i, c in ipairs(list) do labels[i] = c[2] end
  return { label = label, labels = labels, default = default, help = help, enabled = enabled,
    get = function()
      local v = cfg.get(key)
      for i, c in ipairs(list) do if c[1] == v then return i end end
      return default
    end,
    set = function(i) cfg.set(key, list[i][1]) end }
end

local guidance = switch('guidance', 'Quest Guidance', function(i)
  return i == 2 and 'Maps only. Nothing about the quest, no names of unseen places.' or 'Where to go next. Turn it off for maps without spoilers.' end)
guidance.live = true                             -- (the rows under it grey out at once)
local p1, e1 = native.page{
  id = 'nav_guide', entry = 'Navigator: Guidance', title = 'Options: Navigator Guidance',
  entry_help = 'What the Navigator tells you about the quest.',
  rows = {
    guidance,
    switch('arrow', 'Objective Arrow', 'An arrow toward the next objective or its door.', guide),
    switch('hint', 'Next Area Line', 'The line that names the next area, and its hints.', guide),
    switch('minimap_objective', 'Objective on Minimap', 'The next door or goal blinks on the minimap.', guide),
    switch('map_objective', 'Objective on Maps', 'The star and the route on the area and world maps.', guide),
    switch('map_hints', 'Hints on Maps', 'The hint lines under the area and world maps.', guide),
    choice('undiscovered', 'Undiscovered Areas', { { 'auto', 'With guidance' }, { 'show', 'Named' }, { 'hide', 'Hidden' } }, 1,
      'Places you have not been to can be named on the maps or a "?".'),
  },
}

local SIZES = { { 128, 62, 'Small' }, { 176, 84, 'Medium' }, { 240, 116, 'Large' }, { 320, 160, 'Very large' } }
local size_labels = {}
for i, s in ipairs(SIZES) do size_labels[i] = s[3] end
local function minimap() return cfg.get('minimap') ~= false end
local which = { 'Area, then world', 'Area only', 'World only' }
local p2, e2 = native.page{
  id = 'nav_map', entry = 'Navigator: Maps', title = 'Options: Navigator Maps',
  entry_help = 'The minimap, the area map, the world map and their markers.',
  rows = {
    { label = 'Minimap', labels = { 'Top right', 'Top left', 'Bottom right', 'Bottom left', 'Off' }, default = 1,
      help = 'The small map of the room you are in, its corner or off.',
      get = function()
        if not minimap() then return 5 end
        for i, v in ipairs({ 'top-right', 'top-left', 'bottom-right', 'bottom-left' }) do if cfg.get('minimap_pos') == v then return i end end
        return 1
      end,
      set = function(i)
        cfg.set('minimap', i ~= 5)
        if i ~= 5 then cfg.set('minimap_pos', ({ 'top-right', 'top-left', 'bottom-right', 'bottom-left' })[i]) end
      end },
    { label = 'Minimap Size', labels = size_labels, default = 2, help = 'The largest the minimap gets; small rooms take less.',
      get = function()
        local w, best, bd = cfg.get('minimap_w') or 176, 2, 1e9
        for i, s in ipairs(SIZES) do if math.abs(s[1] - w) < bd then best, bd = i, math.abs(s[1] - w) end end
        return best
      end,
      set = function(i) cfg.set('minimap_w', SIZES[i][1]); cfg.set('minimap_h', SIZES[i][2]) end },
    choice('minimap_opacity', 'Minimap Opacity', { { 100, '100%' }, { 85, '85%' }, { 70, '70%' }, { 55, '55%' }, { 40, '40%' }, { 25, '25%' } }, 1,
      'How much of the game shows through the minimap.'),
    { label = 'Map Key Opens', labels = which, default = 1, help = 'M, or L3 on a pad. Both means one after the other.',
      get = function()
        local a, w = cfg.get('area_map') ~= false, cfg.get('world_map') ~= false
        return a and w and 1 or a and 2 or 3
      end,
      set = function(i) cfg.set('area_map', i ~= 3); cfg.set('world_map', i ~= 2) end },
    switch('show_doors', 'Door Markers', 'Doors and ways out on the minimap and the area map.'),
    switch('show_chests', 'Chest Markers', 'Treasure chests you have not opened yet.'),
    switch('show_people', 'People Markers', 'People you can talk to, on the minimap.'),
    switch('show_saves', 'Save Point Markers', 'Save statues on the minimap and the area map.'),
  },
}
_G.nav.pages = { p1, p2 }
if not (p1 and p2) then mod.log('nav: no Options pages (' .. tostring(e1 or e2) .. '): the settings are in the launcher') end
