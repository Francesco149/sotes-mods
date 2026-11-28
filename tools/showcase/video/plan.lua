-- the showcase clips: one run from the boot logos into save slot 8 (savedata07: the owner's Archmage's Tower save,
-- Arche + Sana + Stella Lv17 -- late enough that the town rooms run no arrival events).
-- Ticks are frames (mod.gfx.vclock): 62.5 a second of game time; the clips are encoded at 62.5 (the edit resamples to 60: one
-- frame in 25 dropped).  Menus: >= 16 idle frames between taps, or the game drops some.  The Options pages are filmed from the
-- TITLE's Options (the pause menu remembers its cursor and some views ignore Esc: not scriptable blind).
local N = mod.ui.native
local function cursor() local c = N.status().cursor return c and (c.kind .. ":" .. c.id) or "-" end
local function to(want, key)                          -- step a list until the highlighted row is `want`
  for _ = 1, 30 do
    if cursor() == want then return true end
    press((key or "D") .. "*10 .*18")
  end
  log("cursor never reached %s (at %s)", want, cursor())
end
local function in_scene() local w = mod.game.roster.world() return w ~= nil and w.room ~= 0 and #mod.game.roster.members() > 0 end
local function warp(room)
  for _ = 1, 40 do
    if mod.game.map.event() then press("R*6 .*30") end -- an arrival script waits for the player to move
    local ok, why = main(mod.game.map.warp, room, 0, true)
    if ok then break end
    log("warp %d: %s", room, tostring(why))
    wait(30)
  end
  wait_until(function() return mod.game.map.get().area == room end, 900)
end

mod.gfx.apply{ fps = "60", vsync = true, aspect = "16:9", hud = 100 }
main(mod.game.attract.set, false)                     -- the title stays up (no demo)

-- 1. boot: logos, the opening, the title (the loader's badge, the filled side bars)
rec("title")
wait_until(function() return mod.frame() > 1300 end, 3200)   -- logos + the opening run ~1050 ticks, then the title
wait(300)                                             -- (no Enter here: on the title it = Start, a new game)
stop()

-- 2. the title's Options: Display Settings (Frame Rate's list -> Auto, then Cancel Changes)
-- the title's Options without touching its carousel (a dropped tap can land on Exit): build_title_drive dispatches the
-- title menu's return, 29 = Options (0x58b0d0), as save.load uses 28 — so the next title menu call returns 29 unseen
-- (served at the title's next idle tick: attract is off, its idle return loops back to the title)
local want_options = false
main(function()                                        -- (hooks: on the main Lua thread, see init.lua main())
  for _, nm in ipairs({ "title_menu", "title_menu_se" }) do
    local va = mod.sym.va(nm)
    if va then mod.hook.typed(va, "int __thiscall(void*, int)", { pre = function(ctx)
      if want_options then want_options = false; ctx.blocked, ctx.ret = true, 29 end
    end }) end
  end
end)
want_options = true
if not wait_until(function() return cursor() ~= "-" end, 30000) then log("title Options never opened") end
-- slot 8, requested NOW (the title menu is not running while its Options are up): served the moment they close
main(mod.game.save.load, 7)
press(".*120")
to("0:240")
rec("display")
press(".*30 ent*10 .*100")
to("0:125")                                           -- Frame Rate (ids 120.. in page order)
press(".*40 ent*10 .*70 D*10 .*50 ent*10 .*100")
to("3:37")                                            -- Cancel Changes -> Yes
press(".*20 ent*10 .*50 ent*10 .*60")
stop()

-- 3. the Wardrobe page: the Preset list, the preview following the highlighted look; Cancel Changes after
to("0:241")
rec("wpage")
press(".*20 ent*10 .*110")
to("0:128")                                           -- Preset
press(".*30 ent*10 .*70")
for _ = 1, 6 do press("D*10 .*55") end                -- Original .. Ocean, the preview following
press(".*40 U*10 .*60 ent*10 .*90")                   -- Sakura
to("3:37")
press(".*20 ent*10 .*50 ent*10 .*40")
stop()
press("esc*10 .*60 esc*10 .*80")                      -- back to the title menu

-- into slot 8 (requested above)
if not wait_until(in_scene, 30000) then log("never in a scene (save.load %s)", tostring(mod.game.save.status())) end
wait(60)
press("R*12 .*40")                                    -- (its arrival script waits for a move)

-- 4. widescreen: the street in the game's own 4:3, then 16:9 live
mod.gfx.apply{ aspect = "4:3" }
warp(210110)
wait(120)
rec("wide")
press(".*40 L*70 .*30")
mod.gfx.apply{ aspect = "16:9" }
press(".*50 R*110 .*30 R*60 .*60")
stop()

-- 5. the looks in the field (the edit insets a 2x zoom on Arche)
press("L*30 .*60")
rec("wardrobe")
for _, p in ipairs({ "Original", "Midnight", "Ocean", "Sakura", "Forest" }) do
  wardrobe.preset("arche", p)
  wait(84)
end
stop()
wardrobe.preset("arche", "Sakura")

-- 6. the Recettear branch: arriving plays Recette's welcome (her portrait, the game's own boxes)
warp(210146)
rec("branch")
for _ = 1, 5 do press(".*80 ent*10") end
press(".*60")
stop()
for _ = 1, 80 do                                      -- the rest of the welcome (Recette, then Tear)
  if not mod.game.map.event() then break end
  press("ent*10 .*40")
end
press(".*60")

-- 7. the Hall of Trials: floor 1, its banner, into the maze
main(recettear.hall().start)
if not wait_until(function() local a = mod.game.map.get().area return a >= 245901 and a <= 245905 end, 900) then
  log("hall: not entered (area %d)", mod.game.map.get().area)
end
wait(40)
rec("hall")
press(".*90")                                         -- the floor's banner
for _ = 1, 20 do                                      -- its messages (the banner, Tear's word on the floor)
  if not mod.game.map.event() then break end
  press("ent*10 .*40")
end
press(".*20 R*120 C*8 R*60 .*20 R*80 .*30")
stop()
for _ = 1, 20 do if not mod.game.map.event() then break end press("ent*10 .*40") end

-- 8. outro: back on the street, walking (the end plate goes over it)
warp(210110)
wait(90)
rec("outro")
press("R*90 .*40 L*140 .*60 R*60 .*60")
stop()
log("plan done")
