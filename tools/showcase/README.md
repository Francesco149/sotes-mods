# Showcase video

The SotES Mod Loader showcase (~104 s) — same look and rules as `../recettear-mods/tools/showcase` (its RECIPE.md is
the bar: no text on black, real footage, one feature per segment). Outputs go to `~/Videos/showcase/sotes/`; nothing
derived from the game is committed.

1. **Capture** (the real game on the Windows box, real fonts; uses the owner's screen ~10 min — ask first):
   `tools/showcase/capture.sh OUTDIR` stages `video/` (a tool mod) into `C:\sotes-modded`, runs each plan of `PLANS`
   (default `plan nav1 nav2 nav3`: one game launch each, `video.plan` in oss_mods.cfg; nav1-3 = the Navigator on the
   owner's savedata00 / 02 / 03 — Day 8 road, Korat Caves, Mayberk Manor), encodes
   every clip there (lossless x264 RGB, raw files deleted as they go) and fetches the mkvs (~70 MB). Dry-run the plan
   under wine first with `video.step=6` (every 6th frame) and contact sheets — then delete the raw `.rgb` files.
2. **Music**: BGM 60 (Loch Carudale) = DATA 24001 in the user's `sotesp.dll` (a WMA); convert to wav.
3. **Edit**: `tools/showcase/showcase.py CLIPS CAMERA.MOV MUSIC.wav [--preview] [--only SEG]` — cut points for the
   2026-11-29 capture (loader 098fb97, leader-centred wide camera) are the defaults; CAMERA.MOV = the owner's 180 fps phone recording of the 144 Hz monitor
   (PLIB2514.MOV: stock walks right, Auto 144 walks back, 240 + VSync off walks right — the wipes sit in the pauses).

   **The Steam Deck segment** (`13_deck`, before the end plate): `--deck IMG_0165.MOV` = the owner's phone recording
   of the Deck in Game Mode (2026-12-06 evening, 1080p60, the loader's round-3 smoothness build; replaced IMG_0144):
   library → the launcher's screen → title → world map → the harpy fight; cut points in `DECK`.  Re-render:
   `--render 13_deck --beat 13_ deck` (every other part reused; MUSIC = DATA 24001 from `sotesp.dll`, `7z e` + ffmpeg).

   **A single beat:** `--beat 09_,10_,11_ navigator` also cuts those segments alone with the music →
   `navigator_1080p60.mp4` + its Discord / README copies (2026-12-06: the Navigator, 28.5 s).
   **Reusing parts:** `--render 09_,10_,11_` renders only those segments and reuses the others' parts in
   `OUTDIR/parts_showcase` (when an earlier capture's raw clips are gone). The nav segments (09–11) play one tick per
   60 fps frame (`SMOOTH`: every tick shown, the game at 0.96x); the older ones are read at 62.5 and resampled (one
   tick in 25 dropped). Nav cut points: the Windows capture of 2026-12-06 (navmap recaptured after the label fix).

Wine dry run of one plan (any edition, no Windows): `sml up R --saves steam --mods tools/showcase/video,mods/nav
--modcfg video.plan=nav1`, wait for `mods/video/done.txt`, encode the `.rgb` at once (the next `sml up` re-stages the
mod folder and the raw files go with it).

A wine run has no takeover presenter, so the view stays 640 wide (the world in a 4:3 column, black sides) and fonts
are wine's stand-ins (no Georgia: the world map labels come out narrower and sans): dry runs check the plan's timing
only, the look is the Windows capture's.

Plan pitfalls (each cost a dry run):
- The game clock is virtual during the run (`mod.gfx.vclock`): one tick per frame, so taps and waits are in ticks.
  Switch it on INSIDE the run coroutine: at mod load the clock hook is not installed yet, `vclock(true)` answers nil
  and the game runs on the real clock (~2.3 presents per tick: every clip slowed to ~0.44x). Clips are 62.5 fps =
  one frame per tick; the edit resamples to 60. Injected DInput events carry the GAME's clock (the loader's
  `gfx_game_clock`): the game drops buffered events > 100 ms older than its clock, so taps vanish otherwise.
- Hook-installing calls (`mod.game.save.load`, `mod.hook.typed`, `map.warp`, recettear's hall) go through `main(fn)`,
  and the runner does one FFI op on the main thread after each resume: LuaJIT runs FFI callbacks on the thread of
  the last FFI op — from the plan's coroutine they would run on its suspended stack.
- The title carousel wraps (Option Exit Start Continue Special); a dropped tap can land on Exit. Options are opened by
  making the title menu return 29 (as save.load returns 28), and the save is requested while the Options are up.
- The pause menu remembers its cursor and some views ignore Esc: not scriptable blind — the Options pages are filmed
  from the title.
- Arrival scripts hold `map.event()` until the player moves (nudge, don't press Enter); a long welcome (Recette, Tear)
  needs Enter until the event ends before the next warp.
- The box's `ffmpeg` is a WinGet alias (does not run over ssh): capture.sh finds the real exe; `ssh -n` in loops.
- A save often opens on a scene (the day's recap: a narration box that only Enter closes; class): the nav plans hold
  the game's own dialogue skip AND tap Enter while `map.event()`.
- Walking to a press-Up door: holding a direction turns into a run and overshoots the 64-px zone — walk while far,
  tap when near (`go()` in nav1.lua).
