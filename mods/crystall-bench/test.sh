#!/bin/bash
# Used by .github/workflows/bench.yml: builds the mod and lets it fly through real Minecraft (drawn by the CPU, so only
# the pictures and the way through the tests count, not the speed). test.sh <folder for the results> <version>
R="$1"
V="$2"
cd "$(dirname "$0")"
unset CI # Loom would open the game on a screen of its own
OLDER=
if [ "$V" != 1.21.11 ]; then
  python3 older.py "$PWD/build/older" "$V" || exit 1
  OLDER="-Pmc=$V -Psources=$PWD/build/older"
fi
gradle remapJar --console=plain $OLDER > "$R/compile.txt" 2>&1 || { tail -40 "$R/compile.txt"; exit 1; }
cp build/libs/*.jar "$R/"
sudo apt-get update -q >/dev/null
sudo apt-get install -y -q --no-install-recommends xvfb xauth libgl1-mesa-dri libglx-mesa0 xdotool imagemagick >/dev/null
W="$PWD/run-test"
mkdir -p "$W/mods" "$W/shaderpacks" "$W/plan"
get() { curl -s -A crystall-test -G "https://api.modrinth.com/v2/project/$1/version" "${@:2}" | python3 -c 'import json,sys; print(next(f["url"] for f in json.load(sys.stdin)[0]["files"] if f["primary"]))'; }
for m in sodium iris; do curl -sL -A crystall-test "$(get $m --data-urlencode 'loaders=["fabric"]' --data-urlencode "game_versions=[\"$V\"]")" -o "$W/mods/$m.jar"; done
curl -sL -A crystall-test "$(get makeup-ultra-fast-shaders)" -o "$W/shaderpacks/makeup.zip"
ls -l "$W/mods" "$W/shaderpacks"
printf 'renderDistance:6\nonboardAccessibility:false\nskipMultiplayerWarning:true\ntutorialStep:none\nnarrator:0\nsoundCategory_master:0.0\n' > "$W/options.txt"
echo 1 > "$W/plan/heat"
cat > "$W/plan/plan.json" <<'J'
{"seconds": 14, "words": {}, "tests": [{"id": "own", "name": "Your settings"}, {"id": "fast", "name": "Fast", "view": 5, "fancy": false, "pack": ""},
 {"id": "beautiful", "name": "Beautiful", "view": 9, "fancy": true, "pack": ""}, {"id": "pack:makeup.zip", "name": "MakeUp Ultra Fast", "pack": "makeup.zip"}]}
J
Xvfb :7 -screen 0 1024x600x24 >/dev/null 2>&1 &
export DISPLAY=:7
gradle runClient --console=plain $OLDER -Pplan="$W/plan/plan.json" -PrunDir=run-test > "$R/game.txt" 2>&1 &
G=$!
for i in $(seq 1 130); do
  sleep 5
  import -window root -quality 70 "$R/$(printf %03d $((i * 5))).jpg" 2>/dev/null
  kill -0 $G 2>/dev/null || break
  if grep -q '"done":true' "$W/plan/result.json" 2>/dev/null; then
    sleep 4; import -window root -quality 85 "$R/end.jpg"
    # "Use" in the line of the second test: its settings stay, the world is left
    xdotool mousemove 870 160 click 1; sleep 12; import -window root -quality 85 "$R/left.jpg"
    break
  fi
done
cp "$W/plan/result.json" "$R/" 2>/dev/null
cp "$W/options.txt" "$R/" 2>/dev/null
cp "$W"/crash-reports/* "$R/" 2>/dev/null
pkill -f devlaunchinjector.Main
cat "$W/config/iris.properties"
cat "$R/result.json"
grep -E '^(renderDistance|maxFps|enableVsync|renderClouds|particles):' "$R/options.txt"
grep -q '"done":true' "$R/result.json" && grep -q '"taken":"fast"' "$R/result.json" && grep -q '^renderDistance:5$' "$R/options.txt"
