-- nav2: the Navigator's hints on request, in a dungeon — savedata02 (the owner's save in the Korat Caves, Day 8).
-- Clip "navhint": by default only "Next: here in Korat Caves" (no arrow inside the area: no spoilers); H = the goal
-- ("Find your way through the Korat Caves") + the arrow; H again = the solution; Arche walks a few steps along the arrow.
-- Run with video.plan = nav2.
local function in_scene() local w = mod.game.roster.world() return w ~= nil and w.room ~= 0 and #mod.game.roster.members() > 0 end

mod.gfx.apply{ fps = "60", vsync = true, aspect = "16:9", hud = 100 }
main(mod.game.attract.set, false)
wait_until(function() return mod.frame() > 1300 end, 3200)
main(mod.game.save.load, 2)
if not wait_until(in_scene, 30000) then log("nav2: never in a scene (%s)", tostring(mod.game.save.status())) end
main(mod.game.dialogue.skip, true)                -- the save's opening scene: the game's own skip (held TAB)
for _ = 1, 300 do if not mod.game.map.event() then break end press(".*20 ent*6 .*20 R*4") end
main(mod.game.dialogue.skip, false)
wait(90)

rec("navhint")
press(".*150")                        -- level 0: the area only
nav.more_hints()                      -- (the H key: the plan calls the same function the key does)
press(".*150")                        -- level 1: the goal + the arrow
for _ = 1, 6 do                       -- a few steps along it
  local st = nav.state
  if st.target and st.lead then press(((st.target.x > st.lead.x) and "R" or "L") .. "*10") else press(".*10") end
end
press(".*40")
nav.more_hints()
press(".*220")                        -- level 2: the solution
nav.more_hints()                      -- and back to the area only
press(".*60")
stop()
log("nav2 done")
