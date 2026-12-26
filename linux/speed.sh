#!/usr/bin/env bash
# How much of the processor Crystall for Linux needs without a graphics chip: linux/speed.sh <AppImage> <address of the released one>
NEW=$(readlink -f "$1"); D=$(mktemp -d); bad=0
trap 'kill $(jobs -p) 2>/dev/null' EXIT
export HOME="$D" XDG_RUNTIME_DIR="$D/run" LIBGL_ALWAYS_SOFTWARE=1 DISPLAY=:8; mkdir -p "$D/run"; chmod 700 "$D/run"
curl -fsSL -o "$D/old.AppImage" "$2" || echo "no released version to compare with"
cp "$NEW" "$D/new.AppImage"; chmod +x "$D"/*.AppImage
for v in old new; do [ -f "$D/$v.AppImage" ] && (mkdir "$D/$v"; cd "$D/$v"; "$D/$v.AppImage" --appimage-extract > /dev/null) & done; wait
Xvfb :8 -screen 0 2000x1390x24 +extension GLX > /dev/null 2>&1 & sleep 1
openbox > /dev/null 2>&1 & sleep 1
used() { awk '{print ($14 + $15) * 10}' "/proc/$1/stat"; } # milliseconds of the processor
measure() { # version
  export CRYSTALL_DATA="$D/data-$1-$2"
  local t0; t0=$(date +%s%3N)
  "$D/$1/squashfs-root/usr/bin/crystall" > "$D/$1.log" 2>&1 & local app=$! W="" opened a b c
  for i in $(seq 200); do W=$(xdotool search --onlyvisible --name '^Crystall$' 2>/dev/null | tail -1); [ -n "$W" ] && break; sleep 0.05; done
  opened=$(($(date +%s%3N) - t0))
  xdotool windowsize "$W" 2000 1340 windowmove "$W" 0 20; sleep 4
  a=$(used $app); sleep 8; b=$(used $app)
  for i in 1 2 3 4 5 6 7 8 0; do xdotool mousemove 100 $((60 + i * 40)) click 1; sleep 0.6; done
  c=$(used $app)
  kill -0 $app 2>/dev/null || { echo "FAILED  $1 ended by itself"; cat "$D/$1.log"; bad=1; }
  kill $app; wait $app 2>/dev/null
  IDLE=$(((b - a) / 80))
  [ "$2" = 2 ] && { echo "$1: opened after $opened ms, $a ms of the processor for it, $IDLE % while it searches, $((c - b)) ms for nine pages"; echo "::notice::$1: opened $opened ms, start $a ms, searching $IDLE %, nine pages $((c - b)) ms"; }
}
for v in old new; do [ -d "$D/$v" ] && { measure $v 1; measure $v 2; }; done
[ "$IDLE" -le 5 ] && echo "ok      quiet while it searches" || { echo "FAILED  $IDLE % of the processor while it searches"; bad=1; }
exit $bad
