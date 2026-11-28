-- wardrobe — recolour Arche, Sana and Stella (field sprites) from a Wardrobe page in the game's own Options.
--
-- How: the party's field sheets are 8-bit with each part of the outfit on its own palette ramp (Arche's hair = indices
-- 44..47, her cape 88..95, ...; found by highlighting each ramp on the sheet).  A recolour rewrites those palette
-- entries of the sheet's DATA through the loader's resource overlay (mod.res) and frees the bank's decoded frames
-- (sprites.reload): retail decodes the sheet again on the next draw, with our palette.  Every sheet whose hair + eye
-- ramps (+ skin or headwear) match the character's main sheet is hers (field poses, sword swings, pyjamas): an
-- index is only rewritten
-- where that sheet holds the main sheet's colour, so sheets with another layout keep theirs.
-- Not covered: portraits (HUD face, dialogue, menus) — 24-bit paintings, not palette ramps.
local sprites, res, cfg = mod.game.sprites, mod.res, mod.config
local native = mod.ui and mod.ui.native
if not (sprites and sprites.reload and native) then mod.log("needs loader API 1.14 (mod.ui.native, sprites.reload)") return end

local function R(a, b) local t = {} for i = a, b do t[#t + 1] = i end return t end
local function cat(...) local t = {} for _, l in ipairs({ ... }) do for _, v in ipairs(l) do t[#t + 1] = v end end return t end

-- colour lists (the target is the region's mid tone; the sheet's shading is kept around it)
local HAIR = { { "Original" }, { "Black", 0x2a2630 }, { "Dark Brown", 0x4a3226 }, { "Chestnut", 0x8a5a3a },
  { "Auburn", 0xa04a30 }, { "Red", 0xc03838 }, { "Blonde", 0xe0c070 }, { "Platinum", 0xe8e0c8 },
  { "Silver", 0xb0b4c0 }, { "Pink", 0xf090b0 }, { "Lavender", 0xb098d8 }, { "Blue", 0x5878c8 }, { "Green", 0x58a060 } }
local EYES = { { "Original" }, { "Brown", 0x7a5030 }, { "Amber", 0xc89030 }, { "Green", 0x40a050 },
  { "Teal", 0x30a0a0 }, { "Blue", 0x4070d0 }, { "Violet", 0x8050c0 }, { "Red", 0xc03030 }, { "Grey", 0x808890 } }
local CLOTH = { { "Original" }, { "White", 0xeeeeee }, { "Black", 0x38363e }, { "Red", 0xc83c3c },
  { "Orange", 0xe88a3a }, { "Yellow", 0xe8d050 }, { "Green", 0x58b060 }, { "Teal", 0x40b0a8 },
  { "Sky Blue", 0x88c0f0 }, { "Blue", 0x4868c8 }, { "Purple", 0x8a58c0 }, { "Pink", 0xf0a0c8 }, { "Brown", 0x8a6040 } }

local REGIONS = { { key = "hair", label = "Hair", list = HAIR }, { key = "eyes", label = "Eyes", list = EYES },
  { key = "head", label = "Headwear", list = CLOTH }, { key = "clothes", label = "Clothes", list = CLOTH },
  { key = "accent", label = "Accent", list = CLOTH }, { key = "boots", label = "Boots", list = CLOTH } }

local CHARS = {
  { key = "arche", name = "Arche", res = 1392, parts = {
      hair = R(44, 47), eyes = R(40, 41), head = R(64, 67), clothes = R(80, 83), accent = R(88, 95), boots = R(96, 99) },
    what = { head = "her headband", clothes = "her dress", accent = "her cape", boots = "her boots" } },
  { key = "sana", name = "Sana", res = 1396, parts = {
      hair = R(44, 47), eyes = R(40, 41), head = R(64, 71), clothes = cat(R(80, 83), R(88, 91)), accent = R(84, 87),
      boots = R(96, 99) },
    what = { head = "her hat", clothes = "her coat", accent = "her sleeves", boots = "her boots" } },
  { key = "stella", name = "Stella", res = 1398, parts = {
      hair = R(44, 47), eyes = R(40, 41), head = R(64, 67), clothes = R(84, 87), accent = R(88, 91), boots = R(96, 99) },
    what = { head = "her ribbons", clothes = "her dress", accent = "her skirt front", boots = "her boots" } },
}

-- outfit presets: a whole look at once (region = colour name from the lists above; absent = Original).  The Preset row
-- shows the one the current choices match, else "Custom".
local PRESETS = {
  { "Original", {} },
  { "Crimson", { hair = "Auburn", head = "Black", clothes = "Red", accent = "Black", boots = "Brown" } },
  { "Midnight", { hair = "Black", eyes = "Violet", head = "Purple", clothes = "Black", accent = "Purple", boots = "Black" } },
  { "Forest", { hair = "Chestnut", eyes = "Green", head = "Brown", clothes = "Green", accent = "Brown", boots = "Brown" } },
  { "Snow", { hair = "Platinum", eyes = "Blue", head = "Sky Blue", clothes = "White", accent = "Sky Blue", boots = "White" } },
  { "Sakura", { hair = "Pink", eyes = "Red", head = "White", clothes = "Pink", accent = "White", boots = "Pink" } },
  { "Ocean", { hair = "Blue", eyes = "Teal", head = "White", clothes = "Teal", accent = "Blue", boots = "Blue" } },
  { "Sunflower", { hair = "Blonde", eyes = "Amber", head = "Orange", clothes = "Yellow", accent = "Orange", boots = "Brown" } },
}

-- ── colour maths (HSL) ──
local function rgb_hsl(r, g, b)
  r, g, b = r / 255, g / 255, b / 255
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local l = (mx + mn) / 2
  if mx == mn then return 0, 0, l end
  local d = mx - mn
  local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
  local h
  if mx == r then h = (g - b) / d + (g < b and 6 or 0) elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
  return h / 6, s, l
end
local function hue2(p, q, t)
  if t < 0 then t = t + 1 end
  if t > 1 then t = t - 1 end
  if t < 1 / 6 then return p + (q - p) * 6 * t end
  if t < 1 / 2 then return q end
  if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
  return p
end
local function hsl_rgb(h, s, l)
  local r, g, b
  if s == 0 then r, g, b = l, l, l else
    local q = l < 0.5 and l * (1 + s) or l + s - l * s
    local p = 2 * l - q
    r, g, b = hue2(p, q, h + 1 / 3), hue2(p, q, h), hue2(p, q, h - 1 / 3)
  end
  local function c(x) return math.max(0, math.min(255, math.floor(x * 255 + 0.5))) end
  return c(r), c(g), c(b)
end
local function clamp(x, a, b) return x < a and a or x > b and b or x end
-- recolour a ramp (list of {r,g,b}) to target rgb: hue = target's, lightness / saturation moved so the ramp's mean
-- lands on the target's while its steps (the shading) stay
local function recolour(ramp, target)
  local th, ts, tl = rgb_hsl(math.floor(target / 65536) % 256, math.floor(target / 256) % 256, target % 256)
  local hs, sum_l, sum_s = {}, 0, 0
  for i, c in ipairs(ramp) do
    local h, s, l = rgb_hsl(c[1], c[2], c[3]); hs[i] = { h, s, l }; sum_l = sum_l + l; sum_s = sum_s + s
  end
  local ml, ms = sum_l / #ramp, sum_s / #ramp
  local out = {}
  for i, v in ipairs(hs) do
    local l = clamp(tl + (v[3] - ml), 0.03, 0.97)
    local s = ts < 0.04 and ts or clamp(ts * (ms > 0.05 and v[2] / ms or 1), 0, 1)
    out[i] = { hsl_rgb(th, s, l) }
  end
  return out
end

-- ── the sheets ──
local PAL = 0x20      -- 256 x BGRA palette in a sheet's DATA
local SKIN = R(32, 35)
local function pal_rgb(blob, i) local b, g, r = blob:byte(PAL + 4 * i + 1, PAL + 4 * i + 3); return r, g, b end
local sheets = {}     -- char key -> { {res, module, blob, banks = {...}}, ... }
local ref = {}        -- char key -> main sheet blob
local function scan()
  local by_res = {}
  for b = 1, 924 do
    local i = sprites.bank(b)
    if i and i.res ~= 0 and i.cell_w == 80 then
      local k = i.res .. ":" .. i.module
      by_res[k] = by_res[k] or { res = i.res, module = i.module ~= 0 and i.module or nil, banks = {} }
      table.insert(by_res[k].banks, b)
    end
  end
  for _, c in ipairs(CHARS) do
    ref[c.key] = res.read("DATA", c.res)
    sheets[c.key] = {}
  end
  local n = 0
  for _, s in pairs(by_res) do
    local blob = res.read("DATA", s.res, s.module)
    if blob and #blob > 0x460 then
      for _, c in ipairs(CHARS) do
        local rb = ref[c.key]
        local function same(ixs)
          for _, ix in ipairs(ixs) do
            if blob:sub(PAL + 4 * ix + 1, PAL + 4 * ix + 3) ~= rb:sub(PAL + 4 * ix + 1, PAL + 4 * ix + 3) then return false end
          end
          return true
        end
        -- hers = her hair + eyes, and her skin or her headwear (townsfolk share the brown hair ramp; pyjama sheets
        -- have a paler skin or no hat)
        if rb and same(cat(c.parts.hair, c.parts.eyes)) and (same(SKIN) or same(c.parts.head)) then s.blob = blob; table.insert(sheets[c.key], s); n = n + 1; break end
      end
    end
  end
  for _, c in ipairs(CHARS) do
    local l = {}
    for _, s in ipairs(sheets[c.key]) do l[#l + 1] = s.res end
    mod.log(("%s: sheets %s"):format(c.name, table.concat(l, " ")))
  end
  return n
end

-- ── state: chosen colour index per char / region ──
local state = {}
local function find(list, name) for i, e in ipairs(list) do if e[1] == name then return i end end return 1 end
local function load_state()
  for _, c in ipairs(CHARS) do
    state[c.key] = {}
    local s = cfg.get(c.key) or ""
    for _, rg in ipairs(REGIONS) do state[c.key][rg.key] = 1 end
    for k, v in s:gmatch("(%w+)=([^,]+)") do
      for _, rg in ipairs(REGIONS) do if rg.key == k then state[c.key][k] = find(rg.list, v) end end
    end
  end
end
local function save_state()
  for _, c in ipairs(CHARS) do
    local t = {}
    for _, rg in ipairs(REGIONS) do
      local i = state[c.key][rg.key]
      if i > 1 then t[#t + 1] = rg.key .. "=" .. rg.list[i][1] end
    end
    cfg.set(c.key, table.concat(t, ","))
  end
end

local applied = {}    -- res -> palette string last served (skip identical rebuilds)
local function apply(c, chosen)              -- chosen: the region -> colour index table (default: her saved choices)
  local rb = ref[c.key]
  if not rb then return end
  chosen = chosen or state[c.key]
  for _, s in ipairs(sheets[c.key] or {}) do
    local pal = { s.blob:byte(PAL + 1, PAL + 1024) }   -- BGRA bytes, 1-based
    local changed = false
    for _, rg in ipairs(REGIONS) do
      local ci = chosen[rg.key]
      if ci > 1 then
        local ixs, ramp = {}, {}
        for _, ix in ipairs(c.parts[rg.key]) do
          local o = 4 * ix
          if s.blob:sub(PAL + o + 1, PAL + o + 3) == rb:sub(PAL + o + 1, PAL + o + 3) then
            ixs[#ixs + 1] = ix; ramp[#ramp + 1] = { pal[o + 3], pal[o + 2], pal[o + 1] }
          end
        end
        if #ixs > 0 then
          for k, rgb in ipairs(recolour(ramp, rg.list[ci][2])) do
            local o = 4 * ixs[k]
            pal[o + 1], pal[o + 2], pal[o + 3] = rgb[3], rgb[2], rgb[1]
          end
          changed = true
        end
      end
    end
    local key = s.res .. ":" .. tostring(s.module)
    local ps = changed and string.char(unpack(pal)) or nil
    if applied[key] ~= ps then
      applied[key] = ps
      if ps then res.set("DATA", s.res, s.blob:sub(1, PAL) .. ps .. s.blob:sub(PAL + 1025), s.module)
      else res.clear("DATA", s.res, s.module) end
      for _, b in ipairs(s.banks) do sprites.reload(b) end
    end
  end
end
local function apply_all() for _, c in ipairs(CHARS) do apply(c) end end

load_state()
local t0 = os.clock()
local n = scan()
mod.log(("%d sheets found (%.0f ms)"):format(n, (os.clock() - t0) * 1000))
apply_all()

-- ── the page ──
local cur = 1
local function char() return CHARS[cur] end
local function names(list) local t = {} for i, e in ipairs(list) do t[i] = e[1] end return t end
local rows = {
  { label = "Character", labels = { "Arche", "Sana", "Stella" }, live = true, default = function() return cur end,
    get = function() return cur end, set = function(i) cur = i end,
    help = "Pick a character, then her colours. They show in the field." },
}
local function preset_of(c)                -- the preset index the character's current choices match (else nil)
  for pi, p in ipairs(PRESETS) do
    local same = true
    for _, rg in ipairs(REGIONS) do
      if state[c.key][rg.key] ~= find(rg.list, p[2][rg.key] or "Original") then same = false break end
    end
    if same then return pi end
  end
end
local preset_labels = { "Custom" }
for _, p in ipairs(PRESETS) do preset_labels[#preset_labels + 1] = p[1] end
rows[#rows + 1] = {
  label = "Preset", labels = preset_labels, live = true, default = 2,
  get = function() local pi = preset_of(char()); return pi and pi + 1 or 1 end,
  set = function(i)
    local p = PRESETS[i - 1]
    if not p then return end                 -- "Custom": nothing to apply (it only names a mixed look)
    for _, rg in ipairs(REGIONS) do state[char().key][rg.key] = find(rg.list, p[2][rg.key] or "Original") end
    apply(char())
  end,
  help = function(i)
    local p = PRESETS[(i or 1) - 1]
    if not p then return "Your own mix. Pick a preset to change the whole outfit at once." end
    return ("%s's whole outfit in the %s colours."):format(char().name, p[1])
  end,
}
for _, rg in ipairs(REGIONS) do
  rows[#rows + 1] = {
    label = rg.label, labels = names(rg.list), live = true, default = 1,
    get = function() return state[char().key][rg.key] end,
    set = function(i) state[char().key][rg.key] = i; apply(char()) end,
    help = function()
      local c = char()
      return ("%s's %s."):format(c.name, (c.what[rg.key] or ("her " .. rg.label:lower())):gsub("^her ", ""))
    end,
  }
end
local page, err = native.page{
  id = "wardrobe", entry = "Wardrobe", title = "Options: Wardrobe",
  entry_help = "Change the party's hair, eye and clothes colours.",
  rows = rows,
  on_save = function() save_state() end,
  on_cancel = function() load_state(); apply_all() end,
}
if not page then mod.log("Options page not added: " .. tostring(err)) end

-- ── live preview: the chosen character standing (both facings) at the right of the page, recoloured as you step ──
-- Her own idle: the game's stand clip (static data: base frame + up to 32 frame steps, u16 count +0x42, ticks per step
-- +0x44 — Arche / Sana 0,1,2,1,0,1,2,1,0,1,2,3,0,1,2,1,0,3,2,3 at 14 ticks, Stella 24 steps), read from the exe at
-- these addresses (checked against a live character's clip, SE EN / JP); played on the game's 16 ms tick clock.
local STAND = {
  ["ense-en"] = { arche = 0x600bd8, sana = 0x600bd8, stella = 0x600d70 },
  ["ense-jp"] = { arche = 0x5febd8, sana = 0x5febd8, stella = 0x5fed70 },
}
local clips = {}
local function stand_clip(c)
  if clips[c.key] ~= nil then return clips[c.key] end
  local va = (STAND[mod.edition] or {})[c.key]
  local clip = false
  if va then
    local n, dur = mod.mem.read_u16(va + 0x42), mod.mem.read_u16(va + 0x44)
    if n and dur and n >= 1 and n <= 32 and dur >= 1 and dur <= 120 then
      local base, fr = mod.mem.read_u16(va), {}
      for k = 0, n - 1 do fr[#fr + 1] = base + mod.mem.read_u16(va + 2 + 2 * k) end
      clip = { frames = fr, ms = dur * 16 }
    end
  end
  if not clip then clip = { frames = { 0 }, ms = 1000 } end   -- unknown build: her first pose, still
  clips[c.key] = clip
  return clip
end
local function main_bank(c)
  for _, sh in ipairs(sheets[c.key] or {}) do if sh.res == c.res then return sh.banks[1] end end
end
-- 640 x 480 UI coordinates of the page's right column; with a colour list open, beside the list (the side with room)
local PREVIEW = { x = 512, y = 92, gap = 92, cell = 80 }
local hovered, hovered_char                  -- the look applied for a highlighted choice (nil = her saved choices)
if mod.gfx and mod.gfx.blit and page then
  local t0 = os.clock()
  mod.on_frame(function()
    local st = native.status and native.status()
    -- not while the page window is still opening (retail draws its contents only once it is fully open)
    if not (st and st.open == "wardrobe" and st.ready ~= false) then
      if hovered then apply(hovered_char); hovered = nil end   -- left while a choice was highlighted
      return
    end
    local c = char()
    -- the open list's highlighted choice shows on her as you move through it; closing it puts her choices back
    -- (a pick has gone through the row's set() by then)
    local hov
    if st.popup and st.popup_cursor then
      local i = st.popup_cursor
      if st.popup_row == "Character" then c = CHARS[i] or c
      elseif st.popup_row == "Preset" then
        local p = PRESETS[i - 1]
        if p then hov = {} for _, rg in ipairs(REGIONS) do hov[rg.key] = find(rg.list, p[2][rg.key] or "Original") end end
      else
        for _, rg in ipairs(REGIONS) do
          if rg.label == st.popup_row then
            hov = {} for k, v in pairs(state[c.key]) do hov[k] = v end
            hov[rg.key] = i
          end
        end
      end
    end
    local key = hov and (c.key .. ":" .. table.concat({ hov.hair, hov.eyes, hov.head, hov.clothes, hov.accent, hov.boots }, ",")) or nil
    if key ~= hovered then
      if hov then apply(c, hov) elseif hovered then apply(hovered_char) end
      hovered, hovered_char = key, c
    end
    local b = main_bank(c)
    if not b then return end
    local info = sprites.bank(b)
    local clip = stand_clip(c)
    local f = clip.frames[math.floor((os.clock() - t0) * 1000 / clip.ms) % #clip.frames + 1]
    local x, y = PREVIEW.x, PREVIEW.y
    local r = st.popup and st.popup_rect
    if r then                                             -- keep her in view, clear of the list
      if r.x + r.w + PREVIEW.cell - 16 <= 640 then x = r.x + r.w - 12
      elseif r.x - PREVIEW.cell + 16 >= 0 then x = r.x - PREVIEW.cell + 12 end
      y = math.max(8, math.min(y, 480 - PREVIEW.gap - PREVIEW.cell))
    end
    mod.gfx.blit(b, f, x, y)
    mod.gfx.blit(b, f + (info and info.mirror or 0), x, y + PREVIEW.gap)   -- facing left
  end)
end
-- for scripts (agents, the showcase capture): a whole-outfit preset on one character, live, not saved
local function preset(key, name)
  for _, c in ipairs(CHARS) do
    if c.key == key then
      for _, p in ipairs(PRESETS) do
        if p[1] == name then
          for _, rg in ipairs(REGIONS) do state[key][rg.key] = find(rg.list, p[2][rg.key] or "Original") end
          apply(c)
          return true
        end
      end
      return nil, "no preset " .. tostring(name)
    end
  end
  return nil, "no character " .. tostring(key)
end
_G.wardrobe = { state = state, apply_all = apply_all, sheets = sheets, preset = preset }
