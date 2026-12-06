-- nav1: the Navigator (mods/nav) on the road east of the school — savedata00 (the owner's Day 8 save, story 1310).
-- Clip "navwalk": by default only the area ("Next: here in Road east of the school": no arrow inside the area); H =
-- the goal ("Keep going east with the class") + the arrow to the signpost door; Arche walks there, Up, and in the next
-- room the arrow and the minimap point on.  Run with video.plan = nav1 (capture.sh PLANS="nav1 nav2 nav3").
local function in_scene() local w = mod.game.roster.world() return w ~= nil and w.room ~= 0 and #mod.game.roster.members() > 0 end

mod.gfx.apply{ fps = "60", vsync = true, aspect = "16:9", hud = 100 }
main(mod.game.attract.set, false)
wait_until(function() return mod.frame() > 1300 end, 3200)          -- logos + opening, then the title
main(mod.game.save.load, 0)
if not wait_until(in_scene, 30000) then log("nav1: never in a scene (%s)", tostring(mod.game.save.status())) end
main(mod.game.dialogue.skip, true)                -- the save's opening scene: the game's own skip (held TAB)
for _ = 1, 300 do if not mod.game.map.event() then break end press(".*20 ent*6 .*20 R*4") end
main(mod.game.dialogue.skip, false)
wait(90)

-- walk to the Navigator's target: held while far (a walk), taps when near (holding turns into a run and overshoots
-- a 64-px door), then Up at a press-Up door.  Returns when the room changed or after `max` frames.
local function go(max)
  local room, t = mod.game.map.get().area, 0
  while t < max and mod.game.map.get().area == room do
    local st = nav.state
    local tg, ld = st.target, st.lead
    if not (tg and ld) then press(".*10") t = t + 10
    else
      local dx = tg.x - (ld.x + ld.w / 2)
      local k = dx > 0 and "R" or "L"
      if math.abs(dx) > 9000 then press(k .. "*6") t = t + 6
      elseif math.abs(dx) > 1400 then press(k .. "*2 .*8") t = t + 10
      elseif st.door and not st.door.walk then press(".*10 U*16 .*40") t = t + 66
      else press(k .. "*6") t = t + 6 end
    end
  end
  wait(30)
end

rec("navwalk")
press(".*150")                        -- level 0: the area only
nav.more_hints()                      -- (the plan calls what the H key calls)
press(".*90")                         -- level 1: the goal + the arrow
go(900)                               -- to the door and through it
press(".*120")                        -- the next room: the arrow, the minimap
go(240)
stop()
log("nav1 done")
