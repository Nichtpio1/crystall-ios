#!/bin/bash
# Used by .github/workflows/metal.yml: builds the engine and plays the scenes.
# test.sh <folder for the results> metal|opengl|shaders|compare
set -e
R="$1"
PART="${2%%-*}"
# shaders-1.21.10: the same with an older Minecraft
OLDER=
case "$2" in *-1.21.*) OLDER="${2#*-}" ;; esac
cd "$(dirname "$0")"
uname -a
LIB="$PWD/build/native/libcrystallmetal.dylib"
if [ "$PART" = vulkan ] || [ "$PART" = vulkanpacks ]; then
  # Crystall Vulkan, the engine for Android, drawn by the CPU (lavapipe) and watched by Vulkan's own checks
  bash vulkan/linux.sh "$PWD/build/native"
  LIB="$PWD/build/native/libcrystallvulkan.so"
elif [ "$PART" = mac ]; then
  sw_vers
  bash mac.sh "$R" "$HOME/metal-tools"
elif [ "$PART" = opengl ] || [ "$PART" = iris ]; then
  sudo apt-get update -q >/dev/null
  sudo apt-get install -y -q --no-install-recommends xvfb xauth libgl1-mesa-dri libglx-mesa0 imagemagick >/dev/null
else
sw_vers
bash test-tools.sh "$HOME/metal-tools"
B="$HOME/metal-tools"
ls "$B"/lib | grep -iE "shaderc|spirv-cross" || true
mkdir -p build/native
clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  native/crystall_metal.mm native/translate.cpp -o build/native/libcrystallmetal.dylib \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
fi
VERSION=
if [ -n "$OLDER" ]; then
  python3 older.py "$PWD/build/older" "$OLDER"
  VERSION="-Pmc=$OLDER -Psources=$PWD/build/older"
fi

if [ "$PART" = metal ]; then
  mkdir -p build/ios
  (bash ../../scripts/metal_engine.sh "$PWD/build/ios" "$(xcrun --sdk iphoneos --show-sdk-path)" && echo "the iOS engine builds" || echo "THE IOS ENGINE DOES NOT BUILD") > "$R/ios.txt" 2>&1
  tail -1 "$R/ios.txt"
fi

DISPLAY_RUN=
LIMIT=540
# A command that hangs is stopped after some seconds
bounded() { perl -e 'alarm shift; exec @ARGV' "$@"; }
if [ "$PART" = opengl ] || [ "$PART" = iris ] || [ "$PART" = vulkan ] || [ "$PART" = vulkanpacks ]; then
  DISPLAY_RUN="xvfb-run -a"
  # Drawn by the CPU: only the pictures count
  export CRYSTALL_NO_TIMES=1
  LIMIT=900
  [ "$PART" = iris ] && LIMIT=4800 # waits for a hundred frames in each picture
fi
picture() {
  if [ -x /usr/bin/sips ]; then sips -s format jpeg -s formatOptions 80 "$1" --out "$2" >/dev/null; else convert "$1" -quality 80 "$2"; fi
}

# A game that hangs shows where it hangs, and does not take the other results with it
play() {
  # The same message about Metal is kept three times, not once per frame
  ( set -o pipefail; $DISPLAY_RUN gradle runPictures --console=plain -PmetalLib="$2" -PrunDir="run-$1" -Ptimes="$R/times-$1.txt" $VERSION $3 2>&1 \
    | awk '/World loading finished/ {next} {k = $0; gsub(/0x[0-9a-f]+|[0-9]+/, "#", k)} !/MTL|Metal|validat|Validation|VUID|Crystall Vulkan/ || ++seen[k] <= 3 {print; fflush()}' > "$R/game-$1.txt" ) &
  local p=$! t=0 profiled=
  while kill -0 $p 2>/dev/null; do
    sleep 5; t=$((t + 5))
    if [ $t = 120 ] && [ -x /usr/bin/sample ] && ! ls run-$1/screenshots/*.png >/dev/null 2>&1; then
      echo "$1: no picture after $t s"
      for j in $(pgrep -f devlaunchinjector.Main); do bounded 40 sample $j 2 -file "$R/sample-$1-$j.txt" >/dev/null 2>&1 || true; done
    fi
    if [ -z "$profiled" ] && [ -x /usr/bin/sample ] && ls run-$1/screenshots/*title.png >/dev/null 2>&1; then
      profiled=1
      for j in $(pgrep -f devlaunchinjector.Main); do bounded 40 sample $j 3 -file "$R/profile-$1-$j.txt" >/dev/null 2>&1 || true; done
    fi
    if [ $t -ge $LIMIT ]; then
      echo "$1: still running after $t s"
      for j in $(pgrep -f devlaunchinjector.Main); do
        [ -x /usr/bin/sample ] && bounded 30 sample $j 2 -file "$R/sample-$1-$j.txt" >/dev/null 2>&1
        bounded 20 jstack $j > "$R/stack-$1-$j.txt" 2>/dev/null || true
      done
      pkill -9 -f devlaunchinjector.Main || true
      sleep 5; pkill -9 -f gradle; kill $p 2>/dev/null || true
      break
    fi
  done
  wait $p; local e=$?
  mkdir -p "$R/$1"
  for f in run-$1/screenshots/*.png; do [ -f "$f" ] && picture "$f" "$R/$1/$(basename "$f" .png).jpg"; done
  cp run-$1/crash-reports/* "$R/" 2>/dev/null || true
  cp ~/Library/Logs/DiagnosticReports/java* "$R/" 2>/dev/null || true
  cp hs_err* run-$1/hs_err* "$R/" 2>/dev/null || true
  echo "$1 ended with $e"
  return $e
}
set +e
E=0
# Metal's own checks: every mistake is written to the log, and the game goes on
# Not where the speed is measured: the checks cost time
case "$PART" in vulkan*) export VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation CRYSTALL_VULKAN_CACHE=/tmp ;; esac
[ "$PART" = shaders ] && export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
case "$PART" in
metal) play metal "$LIB" || E=1 ;;
bench)
# With and without the parts of net.crystall.metal.fast, in turns
LIMIT=900
play bench "$LIB" "-Pbench=true -Pfar=12 -Pw=1920 -Ph=1080" || E=1 ;;
scale)
# The Crystall shader in a world drawn smaller, in turns
LIMIT=900
mkdir -p run-scale/shaderpacks
python3 ../crystall-shader/make.py zip run-scale/shaderpacks/crystall.zip
play scale "$LIB" "-Pbench=true -Pfar=10 -Pw=1920 -Ph=1080" || E=1 ;;
speed)
# How long a picture takes in the size of an iPad Air: speed-ours the parts of our shader, speed-packs the known packs and more chunks
export CRYSTALL_SPEED="${2#speed-}"
mkdir -p run-speed/shaderpacks
python3 ../crystall-shader/make.py zip run-speed/shaderpacks/crystall.zip
# The same with the glass in a copy of the whole shadow map, as it was until 1.0b145
if [ "$CRYSTALL_SPEED" = max ]; then
python3 - <<'END'
import zipfile
a = zipfile.ZipFile('run-speed/shaderpacks/crystall.zip')
with zipfile.ZipFile('run-speed/shaderpacks/crystall-old.zip', 'w', zipfile.ZIP_DEFLATED) as b:
    for n in a.namelist():
        t = a.read(n)
        if n.endswith('shaders.properties'):
            assert b'crystall.glass=apart' in t
            t = t.replace(b'crystall.glass=apart', b'')
        b.writestr(n, t)
END
fi
if [ "$CRYSTALL_SPEED" = packs ]; then
  for slug in makeup-ultra-fast-shaders bsl-shaders complementary-reimagined bliss-shader; do
    url=$(curl -s -A crystall-test "https://api.modrinth.com/v2/project/$slug/version" | python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(f["url"] for x in v if x["version_type"]=="release" for f in x["files"] if f["filename"].endswith(".zip")))') || true
    curl -sL -A crystall-test "$url" -o "run-speed/shaderpacks/$slug.zip" || true
  done
  ls -la run-speed/shaderpacks
fi
LIMIT=1800
play speed "$LIB" "-Ppacks=true -Pw=2360 -Ph=1640" || E=1 ;;
crystall)
mkdir -p run-crystall/shaderpacks
python3 ../crystall-shader/make.py zip run-crystall/shaderpacks/crystall.zip
LIMIT=1800
play crystall "$LIB" "-Ppacks=true -Pw=1600 -Ph=900" || E=1 ;;
opengl) play opengl off || E=1 ;;
mac)
# As a player has it: the mod with its engine inside, in a normal window that changes its size, then in full screen
mkdir -p "$R/window" run
soon() { bounded 15 "$@"; }
for look in window full; do
  printf 'onboardAccessibility:false\ntutorialStep:none\nfullscreen:%s\nsoundCategory_master:0.0\n' $([ $look = full ] && echo true || echo false) > run/options.txt
  gradle runClient --console=plain -PmacLib="$PWD/build/native-mac" > "$R/game-$look.txt" 2>&1 & G=$!
  for i in $(seq 60); do sleep 3; grep -q "Drawing with Metal" "$R/game-$look.txt" && break; kill -0 $G 2>/dev/null || break; done
  sleep 25
  soon osascript -e 'tell application "System Events" to set frontmost of (first process whose name is "java") to true'
  sleep 2; soon screencapture -x "$R/window/$look-1.png"
  if [ $look = window ]; then
    soon osascript -e 'tell application "System Events" to tell (first process whose name is "java") to set size of window 1 to {620, 640}'
    sleep 4; soon screencapture -x "$R/window/$look-2.png"
  fi
  grep -q "Drawing with Metal" "$R/game-$look.txt" && pgrep -f devlaunchinjector.Main >/dev/null || E=1
  pkill -f devlaunchinjector.Main; wait $G
done
for f in "$R"/window/*.png; do picture "$f" "${f%.png}.jpg"; rm "$f"; done
cp run/crash-reports/* "$R/" 2>/dev/null
# And the scenes
play metal "$PWD/build/native-mac/libcrystallmetal.dylib" || E=1 ;;
vulkan)
play vulkan "$LIB" || E=1
# The mod for Crystall for Android
mkdir -p "$R/android"
for v in 1.21.11 1.21.10 1.21.8; do
  S=
  [ $v = 1.21.11 ] || { python3 older.py "$PWD/build/older-$v" $v; S="-Pmc=$v -Psources=$PWD/build/older-$v"; }
  rm -f build/libs/*.jar
  gradle remapJar -q --console=plain -Pandroid=true $S > "$R/android-$v.txt" 2>&1 && cp "$(ls build/libs/crystall-metal*.jar | grep -v sources | head -1)" "$R/android/crystall-metal$([ $v = 1.21.11 ] || echo -$v).jar" || E=1
done
ls -l "$R/android" ;;
compare)
# This version and an older one (OLD, a commit), in turns on the same computer: other computers have other speeds
export CRYSTALL_COMPARE=1
HERE="$PWD"
( cd ../.. && git fetch -q --depth 1 origin "$OLD" && git worktree add -q "$HERE/../../../old-version" "$OLD" )
THERE="$(cd ../../../old-version/mods/crystall-metal && pwd)"
rm -rf "$THERE/src/gametest"; cp -R src/gametest "$THERE/src/"; cp build.gradle.kts "$THERE/"
clang++ -std=c++17 -O2 -fobjc-arc -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  "$THERE/native/crystall_metal.mm" "$THERE/native/translate.cpp" -o "$THERE/old.dylib" \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit 2>/dev/null
mkdir -p packs
for slug in bsl-shaders complementary-reimagined makeup-ultra-fast-shaders; do
  url=$(curl -s -A crystall-test "https://api.modrinth.com/v2/project/$slug/version" | python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(f["url"] for x in v if x["version_type"]=="release" for f in x["files"] if f["primary"]))')
  curl -sL -A crystall-test "$url" -o "packs/$slug.zip" || true
done
for n in 1 2; do
  for v in old new; do
    [ $v = old ] && { cd "$THERE"; L="$THERE/old.dylib"; } || { cd "$HERE"; L="$LIB"; }
    mkdir -p run-$v$n/shaderpacks; cp "$HERE"/packs/*.zip run-$v$n/shaderpacks/
    play $v$n "$L" "-Pw=1920 -Ph=1080" || E=1
  done
done
cd "$HERE"
for f in "$R"/times-*.txt; do echo "== $(basename $f .txt)"; cat $f; done > "$R/compare.txt"
;;
shaders|iris|vulkanpacks)
# Shader packs come straight from where their authors publish them and are not kept
mkdir -p run-shaders/shaderpacks
for slug in ${PACKS:-makeup-ultra-fast-shaders bsl-shaders complementary-reimagined complementary-unbound photon-shader bliss-shader solas-shader}; do
  url=$(curl -s -A crystall-test "https://api.modrinth.com/v2/project/$slug/version" | python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(f["url"] for x in v if x["version_type"]=="release" for f in x["files"] if f["primary"]))')
  echo "$slug: $url"
  curl -sL -A crystall-test "$url" -o "run-shaders/shaderpacks/$slug.zip" || true
done
if [ "$PART" = vulkanpacks ]; then
  LIMIT=3000
  mkdir -p run-vulkanpacks; mv run-shaders/shaderpacks run-vulkanpacks/
  play vulkanpacks "$LIB" -Ppacks=true || E=1
elif [ "$PART" = shaders ]; then
  play shaders "$LIB" -Ppacks=true || E=1
else
  # Iris itself, for pictures to compare with. The Metal mod stays out of the way.
  mkdir -p run-iris/mods
  mv run-shaders/shaderpacks run-iris/
  for slug in sodium iris; do
    url=$(curl -s -A crystall-test -G "https://api.modrinth.com/v2/project/$slug/version" --data-urlencode 'loaders=["fabric"]' --data-urlencode 'game_versions=["1.21.11"]' | python3 -c 'import json,sys; print(next(f["url"] for f in json.load(sys.stdin)[0]["files"] if f["primary"]))')
    echo "$slug: $url"
    curl -sL -A crystall-test "$url" -o "run-iris/mods/$slug.jar"
  done
  python3 - <<'PY'
import json
for f, change in (("fabric.mod.json", lambda d: d.pop("breaks")), ("crystall-metal.mixins.json", lambda d: d.update(client=[], mixins=[]))):
    p = "src/main/resources/" + f
    d = json.load(open(p)); change(d); json.dump(d, open(p, "w"))
PY
  export CRYSTALL_IRIS=1
  play iris off -Ppacks=true || E=1
fi
;;
esac
cat "$R"/times-*.txt 2>/dev/null
exit $E
