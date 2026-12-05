#!/bin/bash
# scan_one.sh LEAF — replay a story leaf, sample route state every 4 frames
cd /opt/src/OpenSummoners
L=$1; R=nav-$L; O=/mnt/ephemeral/opensummoners/nav/scans/$L.txt
[ -s "$O" ] && grep -q '^scan ' "$O" && exit 0
W='room,story,script,lx,ly,s32(flags+0x1800) if flags else 0,s32(flags+12*(s32(flags+0x1800)-1)) if flags else 0,s32(flags+12*(s32(flags+0x1800)-1)+4) if flags else 0,party,lid'
nix develop --command ./rd new $R --from $L --force > /dev/null 2>&1
nix develop --command ./rd stop $R > /dev/null 2>&1
nix develop --command ./rd scan $R --from 1 --watch "$W" --every 4 --fresh 2>&1 | grep -v 'game dir\|steamless\|mingw cc\|dev shell\|Bootstrap' > $O.tmp && mv $O.tmp $O
echo "done $L $(wc -l < $O)"
