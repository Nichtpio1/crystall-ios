#!/bin/bash
# Used by .github/workflows/metal.yml: plays plain Minecraft with the Metal agent and takes pictures.
# test.sh <folder for the results> <version> metal|opengl
set -e
R="$1"
V="$2"
cd "$(dirname "$0")"
if [ "$3" = metal ]; then
  brew list shaderc >/dev/null 2>&1 || brew install -q shaderc
  brew list spirv-cross >/dev/null 2>&1 || brew install -q spirv-cross
  B="$(brew --prefix)"
  mkdir -p build
  N=../crystall-metal/native
  clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unguarded-availability-new -dynamiclib -arch arm64 -mmacosx-version-min=13.0 \
    -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" $N/crystall_metal.mm $N/translate.cpp -o build/libcrystallmetal.dylib \
    -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
    -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
    -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
  python3 test/play.py get 26.2
  python3 test/play.py get 26.3
  P=build/play
  # Built like for the app, and once against the version to test: that shows what Mojang changed
  python3 build.py build/agent.jar "$JAVA_HOME" $P/versions/26.2.jar $P/versions/26.3.jar $P/libraries
  if [ "$V" != 26.2 ] && [ "$V" != 26.3 ]; then
    python3 test/play.py get "$V"
    python3 build.py build/other.jar "$JAVA_HOME" $P/versions/26.2.jar "$P/versions/$V.jar" $P/libraries || echo "THE BACKEND DOES NOT COMPILE FOR $V"
  fi
  export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
  AGENT=build/agent.jar
  RUN=
else
  sudo apt-get update -q >/dev/null
  sudo apt-get install -y -q --no-install-recommends xvfb xauth libgl1-mesa-dri libglx-mesa0 libegl1 libegl-mesa0 imagemagick >/dev/null
  AGENT=off
  # Which methods a backend has to have in this version
  python3 test/play.py get "$V"
  J=build/play/versions/$V.jar
  "$JAVA_HOME/bin/javap" -protected -cp "$J" $(unzip -Z1 "$J" | grep -E '^com/mojang/renderpearl/(api|backend/api|backend/common|util|frontend/FrontendGpuDevice)' | grep -E '\.class$' | grep -vE '\$[0-9]|package-info' | sed 's/\.class//;s#/#.#g') > "$R/methods.txt" 2>&1 || true
  RUN=screen
  screen() { xvfb-run -a -s "-screen 0 1280x720x24 +extension GLX" "$@"; }
fi
mkdir -p "$R/pictures"
set +e
$RUN python3 test/play.py "$V" "$R/pictures" $AGENT build/libcrystallmetal.dylib > "$R/game.txt" 2>&1
E=$?
awk '{k = $0; gsub(/0x[0-9a-f]+|[0-9]+/, "#", k)} ++seen[k] <= 3' "$R/game.txt" > "$R/short.txt"; mv "$R/short.txt" "$R/game.txt"
for f in "$R"/pictures/*.png; do
  [ -f "$f" ] || continue
  if [ -x /usr/bin/sips ]; then sips -s format jpeg -s formatOptions 80 "$f" --out "${f%.png}.jpg" >/dev/null; else convert "$f" -quality 80 "${f%.png}.jpg"; fi
  rm "$f"
done
cp build/play/run-*/crash-reports/* "$R/" 2>/dev/null
cp build/play/run-*/hs_err* "$R/" 2>/dev/null
cat "$R/pictures/times.txt"
tail -30 "$R/game.txt"
exit $E
