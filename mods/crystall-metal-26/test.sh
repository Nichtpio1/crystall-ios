#!/bin/bash
# Used by .github/workflows/metal.yml: plays plain Minecraft with the Metal agent and takes pictures.
# test.sh <folder for the results> <version> metal|opengl|dry
# With FABRIC=1: the mod for Macs in Minecraft with Fabric, on a Mac with the engine that players get
# dry: on Linux, with an engine that translates and checks everything but draws nothing (test/dry)
set -e
R="$1"
V="$2"
cd "$(dirname "$0")"
ENGINE=build/libcrystallmetal.dylib
ALL="26.1.2 26.2 26.3 26.4.1"
# Shader packs: only the version that is played, so that one does not hold up the others
if [ "$3" = dry ] || [ "$4" = packs ]; then ALL="$V"; fi
J() { for v in $ALL; do echo $(echo $v | cut -d. -f1,2)=build/play/versions/$v.jar; done; }
MOD="Crystall-Metal-Mac-$(echo $V | cut -d. -f1,2).jar"
if [ "$3" = metal ] && [ -n "$FABRIC" ]; then
  ALL="$V"
  (cd ../crystall-metal && bash mac.sh engine "$HOME/metal-tools")
  mkdir -p build
  python3 test/play.py get $V
  python3 build.py build/agent.jar "$JAVA_HOME" build/play/libraries --fabric ../crystall-metal/build/native-mac/libcrystallmetal.dylib build/mods $(J)
  export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
  AGENT=build/mods/$MOD
  ENGINE=off
  RUN=
  [ "$4" = packs ] && export PACKS="bsl-shaders complementary-reimagined complementary-unbound makeup-ultra-fast-shaders bliss-shader photon-shader"
elif [ "$3" = metal ]; then
  bash ../crystall-metal/test-tools.sh "$HOME/metal-tools"
  B="$HOME/metal-tools"
  mkdir -p build
  N=../crystall-metal/native
  clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
    -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" $N/crystall_metal.mm $N/translate.cpp -o build/libcrystallmetal.dylib \
    -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
    -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
    -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
  for v in $ALL "$V"; do python3 test/play.py get $v; done
  P=build/play
  python3 build.py build/agent.jar "$JAVA_HOME" $P/libraries $(for v in $ALL; do echo $(echo $v | cut -d. -f1,2)=$P/versions/$v.jar; done)
  cp build/agent.jar "$R/"
  export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
  AGENT=build/agent.jar
  RUN=
  [ "$4" = packs ] && export PACKS="bsl-shaders complementary-reimagined complementary-unbound makeup-ultra-fast-shaders solas-shader bliss-shader photon-shader"
else
  sudo apt-get update -q >/dev/null
  sudo apt-get install -y -q --no-install-recommends xvfb xauth libgl1-mesa-dri libglx-mesa0 libegl1 libegl-mesa0 imagemagick >/dev/null
  AGENT=off
  if [ "$3" = dry ]; then
    sudo apt-get install -y -q --no-install-recommends libshaderc-dev libspirv-cross-c-shared-dev g++ >/dev/null
    mkdir -p build
    g++ -std=c++17 -O2 -shared -fPIC -Wall -Itest/dry -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/linux" test/dry/dry.cpp ../crystall-metal/native/translate.cpp \
      -o build/libcrystallmetal.dylib -Wl,-Bsymbolic -Wl,-z,defs -lshaderc -lspirv-cross-c-shared -lpthread
    AGENT=build/agent.jar
    python3 test/play.py get "$V"
    python3 test/api.py "build/play/versions/$V.jar" "$JAVA_HOME" > "$R/api.txt" || true
    export DRY_DRAWS="$R/draws.txt" PACKS="bsl-shaders complementary-reimagined complementary-unbound makeup-ultra-fast-shaders solas-shader"
  fi
  # Quick answer whether the backend still compiles
  for v in $ALL "$V"; do python3 test/play.py get $v; done
  P=build/play
  python3 build.py build/agent.jar "$JAVA_HOME" $P/libraries $(for v in $ALL; do echo $(echo $v | cut -d. -f1,2)=$P/versions/$v.jar; done)
  if [ "$3" = dry ] && [ -n "$FABRIC" ]; then
    python3 build.py build/agent.jar "$JAVA_HOME" $P/libraries --fabric - build/mods $(J)
    AGENT=build/mods/$MOD
  fi
  RUN=screen
  screen() { xvfb-run -a -s "-screen 0 1280x720x24 +extension GLX" "$@"; }
fi
case "$V" in 26.4*) unset PACKS ;; esac  # not there yet
mkdir -p "$R/pictures"
set +e
# The job's own time limit throws everything away: after 24 minutes the game says where it is, and the pictures so far are kept
( sleep 1440
  J=$(pgrep -x java | tail -1)
  [ -n "$J" ] || exit
  "$JAVA_HOME/bin/jstack" "$J" > "$R/threads.txt" 2>&1 &
  [ "$(uname)" = Darwin ] && sample "$J" 3 -file "$R/sample.txt" >/dev/null 2>&1
  sleep 5
  kill -9 "$J" ) & LIMIT=$!
$RUN python3 test/play.py "$V" "$R/pictures" $AGENT $ENGINE > "$R/game.txt" 2>&1
E=$?
kill $LIMIT 2>/dev/null
awk '{k = $0; gsub(/0x[0-9a-f]+|[0-9]+/, "#", k)} ++seen[k] <= 3' "$R/game.txt" > "$R/short.txt"; mv "$R/short.txt" "$R/game.txt"
for f in "$R"/pictures/*.png; do
  [ -f "$f" ] || continue
  if [ -x /usr/bin/sips ]; then sips -s format jpeg -s formatOptions 80 "$f" --out "${f%.png}.jpg" >/dev/null; else convert "$f" -quality 80 "${f%.png}.jpg"; fi
  rm "$f"
done
cp build/play/run-*/crash-reports/* "$R/" 2>/dev/null
cp build/play/run-*/hs_err* "$R/" 2>/dev/null
if [ $E != 0 ] && [ -d ~/Library/Logs/DiagnosticReports ]; then sleep 15; cp ~/Library/Logs/DiagnosticReports/java* "$R/" 2>/dev/null; fi
cat "$R/pictures/times.txt" 2>/dev/null
grep -h '\[Dry\]' "$R/game.txt" | cut -c1-400 | head -60
[ "$3" = dry ] && rm -f "$R"/pictures/*.jpg
tail -30 "$R/game.txt"
# A pack that switched itself off is a failure, even when the game went on
if grep -q "IS NOT ON" "$R/pictures/times.txt" 2>/dev/null; then E=1; fi
exit $E
