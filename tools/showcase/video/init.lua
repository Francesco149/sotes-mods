-- tools/showcase/video — the showcase video's gameplay clips from ONE scripted run of the real game (a tool, not an
-- installable mod: tools/showcase/capture.sh stages it beside the real mods on the Windows box).
--
-- plan.lua is a plain sequential script run as a coroutine, one step per presented frame.  The game clock is virtual
-- for the whole run (mod.gfx.vclock: one 16 ms room-loop tick per frame), so the run plays out the same however slowly
-- the disk takes the frames, and a clip is one frame per tick.  Plan vocabulary:
--   wait(n)                 n frames (= ticks)
--   wait_until(fn[, max])   until fn() is true (max frames, default 1200) -> true | false
--   keys(movie)             queue keys (rd movie syntax, one token per frame: "D*10 .*14 ent*10"); returns its length
--   press(movie)            keys + wait for them
--   rec(name) / stop()      a clip: every presented frame -> mod.dir/NAME.rgb (raw bgr24 854 x 480)
--   log(fmt, ...)           to the loader log
-- done.txt in mod.dir ends the run (capture.sh polls for it).
local ffi = require("ffi")
local P = {}
local co
local wait_n = 0
local cond, cond_max
function P.wait(n) wait_n = math.max(0, math.floor(n)) coroutine.yield() end
function P.wait_until(fn, max)
  cond, cond_max = fn, max or 1200
  coroutine.yield()
  local ok = cond_max > 0
  cond = nil
  return ok
end
-- main(fn, ...) -> fn's results: run fn on the MAIN Lua thread (from the frame callback, outside this coroutine).  Any
-- call that may install a hook must go through here: an FFI callback is bound to the Lua thread that created it, and a
-- hook armed from inside the plan's coroutine later runs on that coroutine's (suspended) stack -> "cannot resume
-- running coroutine" (mod.game.save.load arms the title hooks lazily; mod.hook.typed; recettear's hall).
local main_call, main_ret
function P.main(fn, ...)
  local args = { n = select("#", ...), ... }
  main_call = function() return fn(unpack(args, 1, args.n)) end
  coroutine.yield()
  local r = main_ret; main_ret = nil
  if not r[1] then error(r[2], 2) end
  return unpack(r, 2, r.n)
end
function P.keys(movie) return mod.input.play(movie) end
function P.press(movie) P.wait(mod.input.play(movie)) end
local clip
local step = 1
function P.rec(name)
  if clip then P.stop() end
  clip = name
  assert(mod.gfx.dump(mod.dir .. name .. ".rgb", 854, step))
  mod.log(("[video] rec %s at frame %d"):format(name, mod.frame()))
end
function P.stop()
  if not clip then return end
  local n = mod.gfx.dump()
  mod.log(("[video] clip %s: %d frames"):format(clip, n))
  local f = io.open(mod.dir .. "clips.txt", "a"); f:write(("%s %d\n"):format(clip, n)); f:close()
  clip = nil
end
function P.log(fmt, ...) mod.log("[video] " .. string.format(fmt, ...)) end
setmetatable(P, { __index = getfenv(1) })

local name = (mod.config and mod.config.get("plan")) or "plan"
step = tonumber(mod.config and mod.config.get("step")) or 1                 -- previews: every Nth frame
local chunk, err = loadfile(mod.dir .. name .. ".lua")
if not chunk then mod.log("[video] " .. tostring(err)) return end
setfenv(chunk, P)
os.remove(mod.dir .. "done.txt"); os.remove(mod.dir .. "clips.txt")
-- (the clock hook is installed after mods load: switched on from the first frame, inside the run — at load time
-- vclock(true) answers nil, "no game clock hook" and the whole capture ran on the real clock: ~2.3 presents per tick)
co = coroutine.create(function()
  local on, why = mod.gfx.vclock(true)
  local ok, e
  if on then ok, e = pcall(chunk) else ok, e = false, "vclock: " .. tostring(why) end
  if not ok then mod.log("[video] plan: " .. tostring(e)) end
  P.stop()
  local f = io.open(mod.dir .. "done.txt", "w"); f:write(ok and "done\n" or ("error: " .. tostring(e) .. "\n")); f:close()
  mod.gfx.vclock(false)
end)
mod.on_frame(function()
  -- (a frame can run INSIDE a plan step: a call that runs the game's own frame loop re-enters here)
  if not co or coroutine.status(co) ~= "suspended" then return end
  if main_call then
    local f = main_call; main_call = nil
    main_ret = { n = 0 }
    main_ret = (function(...) return { n = select("#", ...), ... } end)(pcall(f))
  elseif wait_n > 0 then wait_n = wait_n - 1 return end
  if cond then
    cond_max = cond_max - 1
    local ok, r = pcall(cond)
    if not (ok and r) and cond_max > 0 then return end
  end
  local ok, e = coroutine.resume(co)
  -- LuaJIT runs an FFI callback (every typed hook) on the Lua thread of the LAST FFI operation (ctype_cts sets
  -- cts->L): after the plan's coroutine used FFI and yielded, the next hooked game call would run on its suspended
  -- stack ("cannot resume running coroutine").  One FFI op here, on the main thread, points it back.
  ffi.typeof("int")
  if not ok then mod.log("[video] " .. debug.traceback(co, tostring(e))) co = nil end
end)
