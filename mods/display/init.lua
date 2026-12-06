-- display — the Display Settings page in the game's own Options (title Options and F1 → System → Options).
-- Rows go through the loader's mod.gfx (graphics layer: takeover present, widescreen, frame interpolation); the page is
-- mod.ui.native (retail's own options page).  Values apply on the page's Save and Exit (retail's convention), are
-- saved as display.* in oss_mods.cfg and applied again at every start.
local cfg, gfx = mod.config, mod.gfx
local native = mod.ui and mod.ui.native
if not native then mod.log("needs loader API 1.14 (mod.ui.native)") return end

-- ── saved settings → the loader at start (unset = oss_loader.cfg's value if it sets one, else the defaults below) ──
local KEYS = { "display", "scale", "filter", "aspect", "hud", "fps", "vsync" }
local DEFAULTS = { display = "windowed", scale = 2, filter = "sharp", aspect = "auto", hud = 100, fps = "auto", vsync = true }
local function saved(k)
  local v = cfg.get(k)
  if v == "" or v == 0 and k == "scale" or v == -1 then return DEFAULTS[k] end
  if k == "vsync" then return v == "on" end
  return v
end
if gfx then
  -- An unset row defers to oss_loader.cfg when that sets the key (the Steam Deck launcher writes borderless / 16:10 /
  -- sharp there); a loader without info().cfg_set (older than 0.1.0 + 2026-12-06) gets the mod's defaults as before.
  local from_cfg = (gfx.info() or {}).cfg_set or {}
  local boot = {}
  for _, k in ipairs(KEYS) do
    local v = cfg.get(k)
    local unset = v == "" or v == 0 and k == "scale" or v == -1
    if not (unset and from_cfg[k]) then boot[k] = saved(k) end
  end
  if next(boot) then
    local ok, how = gfx.apply(boot)
    mod.log(("saved settings applied at start: %s"):format(ok and tostring(how or "ok") or tostring(how)))
  end
end

local function info() return gfx and gfx.info() or {} end
local function idx_of(list, v, dflt) for i, x in ipairs(list) do if x == v then return i end end return dflt or 1 end

-- staged values (Save and Exit applies them in one gfx.apply)
local stage = {}
local function staged(k) if stage[k] ~= nil then return stage[k] end return info()[k] end
local NA = { "n/a" }
local function row(spec)
  if not gfx then   -- no graphics layer in this loader: show the row greyed
    return { label = spec.label, labels = NA, get = function() return 1 end, set = function() end,
             enabled = function() return false end, help = "Needs the loader's graphics layer (mod.gfx)." }
  end
  return {
    label = spec.label, labels = spec.labels, default = spec.default, help = spec.help, enabled = spec.enabled,
    get = function()
      local v = staged(spec.key)
      if spec.key == "display" and v == "off" then v = "windowed" end   -- the game's own window = Windowed
      return idx_of(spec.values, v, spec.default)
    end,
    set = function(i) stage[spec.key] = spec.values[i] end, live = true,   -- staged on each pick (Save applies)
  }
end

local DISPLAY = { values = { "windowed", "borderless" }, labels = { "Windowed", "Borderless" } }
local rows = {
  row{ key = "display", label = "Display Mode", values = DISPLAY.values, labels = DISPLAY.labels, default = 1,
       help = "Windowed, or Borderless (the whole screen)." },
  row{ key = "scale", label = "Window Size", values = { 1, 2, 3, 4 }, labels = { "1x", "2x", "3x", "4x" }, default = 2,
       enabled = function() local d = staged("display"); return d == "windowed" or d == "off" end,
       help = function(i)
         local w, h = (info().view_w or 640) * i, (info().view_h or 480) * i
         return ("The window's starting size: %dx%d. Drag its edge to resize."):format(w, h)
       end },
  row{ key = "filter", label = "Scaling", values = { "pixel", "sharp", "smooth" },
       labels = { "Pixel-perfect", "Sharp", "Smooth" }, default = 2,
       help = function(i)
         return ({ "Whole multiples only: every pixel the same size (black borders).",
                   "Fills the screen; pixels stay crisp, edges softened by 1 pixel.",
                   "Fills the screen with a soft, filtered picture." })[i] or ""
       end },
  row{ key = "aspect", label = "Aspect Ratio", values = { "4:3", "16:10", "16:9", "21:9", "auto" },
       labels = { "4:3 (original)", "16:10", "16:9", "21:9", "Auto (screen)" }, default = 5,
       help = "Wider ratios show more of the world at the sides." },
  row{ key = "hud", label = "HUD Position", values = { 100, 75, 50, 25, 0 },
       labels = { "Screen edges", "75%", "50%", "25%", "4:3 frame" }, default = 1,
       enabled = function() local a = staged("aspect"); return a ~= nil and a ~= "4:3" end,
       help = "Widescreen: where the status bars sit, from the screen edges to the 4:3 frame." },
  row{ key = "fps", label = "Frame Rate", values = { "60", "auto", "120", "144", "165", "240" },
       labels = { "60 (original)", "Auto (screen)", "120", "144", "165", "240" }, default = 2,
       help = function(i)
         if i == 1 then return "The game's own 60 frames per second." end
         local m = gfx and gfx.monitor and gfx.monitor() or {}
         return "Smoothed movement above 60" .. ((m.hz or 0) > 1 and (" (screen: " .. m.hz .. " Hz)") or "") .. "."
       end },
  row{ key = "vsync", label = "VSync", values = { true, false }, labels = { "On", "Off" }, default = 1,
       help = "Wait for the screen's refresh: no tearing." },
}

local page, err = native.page{
  id = "display", entry = "Display Settings", title = "Options: Display Settings",
  entry_help = "Alter the window, widescreen and frame rate settings.",
  rows = rows,
  on_save = function()
    if not gfx or not next(stage) then stage = {} return end
    local ok, how = gfx.apply(stage)
    mod.log(("apply: %s"):format(ok and tostring(how or "ok") or tostring(how)))
    if ok then
      for k, v in pairs(stage) do
        if k == "vsync" then cfg.set(k, v and "on" or "off") else cfg.set(k, v) end
      end
    end
    stage = {}
  end,
  on_cancel = function() stage = {} end,
}
if not page then mod.log("Options page not added: " .. tostring(err)) end
