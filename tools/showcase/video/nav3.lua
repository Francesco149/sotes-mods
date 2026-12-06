-- nav3: the Navigator's world map — savedata03 (the owner's Day 10 save in Mayberk Manor, story 1500: the Weathervane
-- Tower next).  Clip "navmap": M = the painted world map, the gold route from Chartreux across to the tower; closed.
-- Run with video.plan = nav3.
local function in_scene() local w = mod.game.roster.world() return w ~= nil and w.room ~= 0 and #mod.game.roster.members() > 0 end

mod.gfx.apply{ fps = "60", vsync = true, aspect = "16:9", hud = 100 }
main(mod.game.attract.set, false)
wait_until(function() return mod.frame() > 1300 end, 3200)
main(mod.game.save.load, 3)
if not wait_until(in_scene, 30000) then log("nav3: never in a scene (%s)", tostring(mod.game.save.status())) end
main(mod.game.dialogue.skip, true)
for _ = 1, 300 do if not mod.game.map.event() then break end press(".*20 ent*6 .*20 R*4") end
main(mod.game.dialogue.skip, false)
wait(120)

rec("navmap")
press(".*80")                         -- the room, "Next: <area>"
nav.toggle_map(true)                  -- (the plan calls what the M key calls)
press(".*260")
nav.toggle_map(false)
press(".*50")
stop()
log("nav3 done")
