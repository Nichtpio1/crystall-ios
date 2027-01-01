#!/usr/bin/env bash
# mac/test.sh check <folder of build.sh> <folder for the results>   lets the app's code talk to Crystall's own
# mac/test.sh look <folder with Crystall.app> <folder for the pictures>   opens every page with a made-up iPad
set -e
HERE=$(cd "$(dirname "$0")/.." && pwd)
WHAT=$1; shift
D=$(mktemp -d) APP=$1/Crystall.app/Contents/MacOS/Crystall
mkdir -p "$2"; P=$(cd "$2" && pwd)
N="$HERE/Natives" M="$HERE/mac"
(cd "$HERE/windows" && dotnet build -c Release Crystall.Check -o "$D/check" -v q -nologo > "$D/dotnet.log" 2>&1 || cat "$D/dotnet.log") & NET=$!
bad=0
trap 'kill $(jobs -p) 2>/dev/null || true' EXIT
if [ "$WHAT" = check ]; then
clang -O1 -fobjc-arc -Wno-unguarded-availability-new -I"$N/steamstream" "$N"/pclink/{link,link_client,known,invite,far,link_stream,test_link}.m "$N"/steamstream/sender.m -o "$D/test_link" -Wl,-undefined,dynamic_lookup \
  -framework Security -framework Foundation -framework ImageIO -framework CoreGraphics -framework Metal -framework QuartzCore -framework CoreVideo -framework CoreMedia -framework VideoToolbox -framework AudioToolbox & LINK=$!
swiftc -Onone -D TEST -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" -import-objc-header "$M/Bridge.h" "$M"/Sources/*.swift "$M/Test/Test.swift" "$1/objects-$(uname -m)"/*.o \
  -framework Security -framework ImageIO -framework CoreGraphics -o "$D/test"
wait $LINK; wait $NET
# Twice at most: a Mac at GitHub is now and then too slow for the picture. A real mistake fails twice
for try in 1 2; do
dotnet "$D/check/Crystall.Check.dll" files "$D/pad" > /dev/null
"$D/test_link" "$D/pad" > "$D/port" 2> "$D/pad.log" & PAD=$!
for i in $(seq 50); do [ -s "$D/port" ] && break; sleep 0.2; done
"$D/test" "$(cat "$D/port")" "$D/pad" > "$D/try.log" 2>&1 && bad=0 || { bad=1; tail -5 "$D/pad.log"; }
if [ $bad = 1 ] && [ $try = 1 ]; then sed 's/FAILED/slow?/' "$D/try.log"; kill $PAD; wait $PAD 2>/dev/null || true; rm -rf "$D/pad" "$D/port"; sleep 5; else cat "$D/try.log"; break; fi
done
# The input as Crystall got it
grep -hE '^(key|mouse|pad|text|move|place)' "$D/pad.log" "$D/pad"/*.txt 2>/dev/null | sort | uniq -c | head -20 || true
# A film to look at the play window with
kill $PAD; wait $PAD 2>/dev/null || true # both want the same port
dotnet "$D/check/Crystall.Check.dll" files "$D/pad2" > /dev/null
"$D/test_link" "$D/pad2" > "$D/port2" 2> /dev/null &
for i in $(seq 50); do [ -s "$D/port2" ] && break; sleep 0.2; done
PAD_ROOT="$D/pad2" KEEP_H264="$P/stream.h264" dotnet "$D/check/Crystall.Check.dll" pad 127.0.0.1 "$(cat "$D/port2")" > "$D/check.log" 2>&1 || { grep -a FAILED "$D/check.log" | sed "s/FAILED/not ok/"; grep -v "^ok" "$D/check.log" | head -4; }
ls -la "$P/stream.h264" || true
exit $bad
fi
wait $NET

F="$D/fake"
for v in "Fabric 1.21.11" "1.21.11" "Fabric 26.2"; do mkdir -p "$F/$v/mods" "$F/$v/saves" "$F/$v/screenshots" "$F/$v/shaderpacks"; done
V="$F/Fabric 1.21.11"
i=0
for w in "Skyblock" "Survival with friends" "Redstone lab" "Hardcore 3"; do mkdir -p "$V/saves/$w/region"; echo x > "$V/saves/$w/level.dat"; head -c $((2000000 * (i + 1))) /dev/urandom > "$V/saves/$w/region/r.0.0.mca"; touch -t "202612$((23 - i * 3))1804" "$V/saves/$w/level.dat"; i=$((i + 1)); done
for m in fabric-api-0.140.2+1.21.11 sodium-fabric-0.8.2+mc1.21.11 iris-fabric-1.10.4+mc1.21.11 lithium-fabric-0.21.1+mc1.21.11 modmenu-17.0.0; do head -c 700000 /dev/zero > "$V/mods/$m.jar"; done
mv "$V/mods/modmenu-17.0.0.jar" "$V/mods/modmenu-17.0.0.jar.disabled"
for s in 1 2 3; do sips -c 387 640 --cropOffset 0 $((s * 200)) -s format png "$HERE/website/sky.jpg" --out "$V/screenshots/2026-12-2${s}_18.0$s.00.png" > /dev/null; done
sips -c 64 64 -s format png "$HERE/website/sky.jpg" --out "$V/saves/Skyblock/icon.png" > /dev/null
dotnet "$D/check/Crystall.Check.dll" fake 51515 "$F" "$P/stream.h264" > "$D/fake.log" 2>&1 &
# macOS may ask whether something is allowed, and nobody is there to answer
soon() { perl -e 'alarm 15; exec @ARGV' "$@"; }
dns-sd -P "iPad Air" _crystall._tcp local 51515 ipad.local 192.0.2.7 > /dev/null 2>&1 &
export CRYSTALL_DATA="$D/data"
soon osascript -e 'tell application "System Events" to tell every process whose visible is true and name is not "Finder" to set visible to false' 2>/dev/null || true
# In front, as when somebody opened it
front() {
  soon osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow" of window 1' > /dev/null 2>&1 || true
  soon osascript -e 'tell application "System Events" to set frontmost of (first process whose name is "Crystall") to true' || true
}
# Hundredths of a second of work so far
used() { ps -o time= -p "$1" 2>/dev/null | awk -F'[:.]' '{print ($1 * 60 + $2) * 100 + $3}'; }
look() { # name, page, seconds, [light]
  soon osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $([ "$4" = light ] && echo false || echo true)" || true
  CRYSTALL_PAGE=$2 "$APP" > "$D/$1.log" 2>&1 & local pid=$!
  sleep 4; front; sleep "$3"
  # A page that nobody touches has nothing to do
  local a b; a=$(used $pid); sleep 3; b=$(used $pid)
  echo "$1: $(((b - a) / 3)) % of a processor, $b so far"
  [ $(((b - a) / 3)) -lt 60 ] || [ "$2" = play ] || { echo "FAILED  $1 never rests"; bad=1; }
  if kill -0 $pid 2>/dev/null; then soon screencapture -x "$P/$1.png" || echo "no picture of $1"; kill $pid; wait $pid 2>/dev/null || true
  else echo "FAILED  $1: the app ended by itself"; tail -20 "$D/$1.log"; bad=1; fi
}
look 0-first home 8
export CRYSTALL_STILL=1
for try in 1 2; do
CRYSTALL_PAIR=127.0.0.1:51515 CRYSTALL_PAGE=home "$APP" > "$D/pair.log" 2>&1 & pid=$!
sleep 8; soon screencapture -x "$P/1-code.png" || true
sleep 12; soon screencapture -x "$P/2-paired.png" || true
# What it is doing, if it did not ask
grep -q '"key"' "$D/data/settings.json" || { sample $pid 1 -mayDie 2>/dev/null | sed -n "/Call graph/,/^\$/p" | head -45; tail -5 "$D/pair.log" "$D/fake.log"; }
kill $pid 2>/dev/null || { echo "FAILED  pairing: the app ended by itself"; bad=1; }
wait $pid 2>/dev/null || true
grep -q '"key"' "$D/data/settings.json" && break
done
grep -q '"key"' "$D/data/settings.json" || { echo "FAILED  not paired"; bad=1; }
look 3-worlds worlds 12
look 4-mods mods 12
look 5-get get 14
look 6-shots shots 14
look 7-streaming streaming 8
CRYSTALL_REPORT=1 look 9-report home 9
S="$D/support"; mkdir -p "$S/minecraft/versions/fabric-loader-0.18.1-1.21.11" "$S/PrismLauncher/instances/Survival/minecraft/mods"
echo '{"components":[{"uid":"net.minecraft","version":"1.21.8"},{"uid":"net.fabricmc.fabric-loader","version":"0.18.1"}]}' > "$S/PrismLauncher/instances/Survival/mmc-pack.json"
echo x > "$S/PrismLauncher/instances/Survival/minecraft/mods/Crystall-Metal-Mac-1.21.8.jar"
CRYSTALL_SUPPORT="$S" look 7b-metal metal 8
look 8-settings settings 10
look 9-play play 16
look a-home-light home 12 light
look b-worlds-light worlds 12 light
cat "$D"/*.log | grep -iE 'fatal|crash|error' | grep -v ' 0 Error' | head -10 || true
tail -8 "$D/fake.log" || true
exit $bad
