#!/bin/bash
# usage: take.sh NAME SECS [extra rec_bg args e.g. -frameidx]
# env: FILM = work folder name in %TEMP% (e.g. jaj), SPID = our Studio PID (Get-Process RobloxStudioBeta)  (19.11.2026: no hard-coded folder/PID)
: "${FILM:?set FILM=<work folder in TEMP>}"; : "${SPID:?set SPID=<Studio PID>}"
D="$TEMP/$FILM"; cd "$D"
W=$(cygpath -w "$D")
N=$1; S=$2; shift 2
OUT="$(cygpath -w "$D/rec/$N.mp4")"
mkdir -p "$D/rec"; rm -f "$D/rec/$N.mp4.started"
powershell -NoProfile -ExecutionPolicy Bypass -File "$W\fakefocus.ps1" -spid $SPID -secs $((S+20)) -mode 3 -iv 15 > "$D/rec/$N.ff.log" 2>&1 &
sleep 2
powershell -NoProfile -ExecutionPolicy Bypass -File "$W\rec_bg.ps1" -out "$OUT" -secs $S -spid $SPID -film $FILM -noblip -refresh 200 "$@" > "$D/rec/$N.log" 2>&1
echo "exit $?"
