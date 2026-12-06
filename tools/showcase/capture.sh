#!/usr/bin/env bash
# tools/showcase/capture.sh OUTDIR [PLANS="plan nav1 nav2 nav3"] — the showcase clips from the real game on the Windows box (the hand-play copy
# C:\sotes-modded: real fonts, the owner's saves).  Refreshes the copy (the loader's tools/win/deploy-modded.sh), stages
# tools/showcase/video beside the mods with keepactive=1 (the game runs on while not in front), launches it through the
# task sml-win-launch, waits for the plan (video/plan.lua) to write done.txt, encodes every clip ON THE BOX
# (raw bgr24 854x480 -> lossless x264 RGB mkv at 62.5 fps = one frame per game tick; each raw file deleted after its encode), fetches the mkvs into
# OUTDIR, then closes the game by its pid and puts the copy back (cfg restored, tool mod removed).
# It uses the owner's screen for its length (~10 min): ask first.  ssh rules for that box: no client timeouts, never kill
# an ssh mid-command (OpenSummoners memory).
set -euo pipefail
OUT=${1:?OUTDIR}; mkdir -p "$OUT"
HERE="$(cd "$(dirname "$0")" && pwd)"; LOADER="${LOADER:-$HERE/../../../sotes-mod-loader}"
H="${WIN_HOST:-win-wifi}"; G='C:\sotes-modded'
# ssh over the box's wifi drops now and then (exit 255 = no connection: the command never ran) -> retry those
q() {
  local out rc k
  for k in 1 2 3 4 5; do
    out=$(ssh -n "$H" "$1" 2>&1) && rc=0 || rc=$?
    [ "$rc" != 255 ] && break
    echo "   (ssh failed, retry $k)" >&2; sleep 5
  done
  printf '%s\n' "$out" | { grep -v '^\*\*' || true; } | tr -d '\r'
}

PLANS="${PLANS:-plan nav1 nav2 nav3}"              # video/<plan>.lua — one game launch each (nav*: the Navigator, other saves)
echo ">> refresh the modded copy"
MODS="${MODS:-trainer dashboard testroom recettear display wardrobe nav}" bash "$LOADER/tools/win/deploy-modded.sh" | tail -1
echo ">> stage the tool mod"
q "Remove-Item -Recurse -Force $G\\mods\\video -ea 0; Copy-Item $G\\oss_loader.cfg C:\\sml-win\\capture.cfg.bak -Force; Add-Content $G\\oss_loader.cfg 'keepactive=1'; if (Test-Path $G\\oss_mods.cfg) { Copy-Item $G\\oss_mods.cfg C:\\sml-win\\capture.mods.bak -Force } else { Remove-Item C:\\sml-win\\capture.mods.bak -ea 0 }" >/dev/null
scp -q -r "$HERE/video" "$H:C:/sotes-modded/mods/" 2>&1 | grep -v '^\*\*' || true
# the box's ffmpeg is a WinGet alias (an app execution alias: does not run in an ssh session) -> the real exe
FF=$(q '(Get-ChildItem $env:LOCALAPPDATA\Microsoft\WinGet\Packages -Recurse -Filter ffmpeg.exe -ea 0 | Select -First 1).FullName' | tail -1)
: > "$OUT/clips.txt"
for P in $PLANS; do
  echo ">> plan $P: launch"
  q "if (Test-Path C:\\sml-win\\capture.mods.bak) { Copy-Item C:\\sml-win\\capture.mods.bak $G\\oss_mods.cfg -Force } else { Remove-Item $G\\oss_mods.cfg -ea 0 }; Add-Content $G\\oss_mods.cfg 'video.plan = $P'; Remove-Item $G\\mods\\video\\done.txt -ea 0" >/dev/null
  q "Set-Content C:\\sml-win\\launch.txt \"$G\`nsotes_en.exe\"; Start-ScheduledTask sml-win-launch; Start-Sleep 8; Get-Content C:\\sml-win\\pid.txt" | tail -1 > "$OUT/.pid"
  echo "   pid $(cat "$OUT/.pid")"
  for i in $(seq 360); do
    st=$(q "if (Test-Path $G\\mods\\video\\done.txt) { Get-Content $G\\mods\\video\\done.txt } else { 'running' }" | tail -1)
    [ "$st" != running ] && break
    sleep 10
  done
  echo "   $st"; q "Get-Content $G\\mods\\video\\clips.txt" | tee -a "$OUT/clips.txt" > "$OUT/.clips"
  echo ">> plan $P: encode on the box"
  while read -r name n; do
    [ -z "$name" ] && continue
    q "& '$FF' -v error -y -f rawvideo -pix_fmt bgr24 -s 854x480 -framerate 62.5 -i $G\\mods\\video\\$name.rgb -c:v libx264rgb -crf 0 -preset medium $G\\mods\\video\\$name.mkv; if (\$?) { Remove-Item $G\\mods\\video\\$name.rgb }" >/dev/null
    scp -q "$H:C:/sotes-modded/mods/video/$name.mkv" "$OUT/" < /dev/null 2>&1 | grep -v '^\*\*' || true
    echo "   $name: $(du -h "$OUT/$name.mkv" 2>/dev/null | cut -f1)"
  done < <(tr -d '\r' < "$OUT/.clips")
  q "Stop-Process -Id $(cat "$OUT/.pid") -ea 0; Start-Sleep 2" >/dev/null
  q "Select-String -Path $G\\oss_modloader.log -Pattern '\\[video\\]' | % { \$_.Line }" >> "$OUT/video.log" || true
done
echo ">> restore the copy"
q "Copy-Item C:\\sml-win\\capture.cfg.bak $G\\oss_loader.cfg -Force; if (Test-Path C:\\sml-win\\capture.mods.bak) { Copy-Item C:\\sml-win\\capture.mods.bak $G\\oss_mods.cfg -Force } else { Remove-Item $G\\oss_mods.cfg -ea 0 }; Remove-Item -Recurse -Force $G\\mods\\video -ea 0" >/dev/null
echo ">> done: $OUT"
