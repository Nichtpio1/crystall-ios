#!/bin/bash
# Used by .github/workflows/metal.yml: builds the engine and plays the scenes with OpenGL and with Metal.
set -e
R="$1"
cd "$(dirname "$0")"
sw_vers; uname -m
brew list shaderc >/dev/null 2>&1 || brew install -q shaderc
brew list spirv-cross >/dev/null 2>&1 || brew install -q spirv-cross
B="$(brew --prefix)"
ls "$B"/lib | grep -iE "shaderc|spirv-cross" || true
mkdir -p build/native
clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unguarded-availability-new -dynamiclib -arch arm64 -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  native/crystall_metal.mm native/translate.cpp -o build/native/libcrystallmetal.dylib \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
LIB="$PWD/build/native/libcrystallmetal.dylib"

# A game that hangs shows where it hangs, and does not take the other results with it
play() {
  ( gradle runPictures --console=plain -PmetalLib="$2" -PrunDir="run-$1" -Ptimes="$R/times-$1.txt" > "$R/game-$1.txt" 2>&1 ) &
  local p=$! t=0
  while kill -0 $p 2>/dev/null; do
    sleep 5; t=$((t + 5))
    if [ $t -ge 600 ]; then
      echo "$1: still running after $t s"
      jps -l
      for j in $(jps -q); do jstack $j > "$R/stack-$1-$j.txt" 2>/dev/null || true; done
      pkill -f KnotClient || true
      sleep 5; kill $p 2>/dev/null || true
      break
    fi
  done
  wait $p; local e=$?
  mkdir -p "$R/$1"
  for f in run-$1/screenshots/*.png; do [ -f "$f" ] && sips -s format jpeg -s formatOptions 80 "$f" --out "$R/$1/$(basename "$f" .png).jpg" >/dev/null; done
  cp run-$1/crash-reports/* "$R/" 2>/dev/null || true
  cp ~/Library/Logs/DiagnosticReports/java* "$R/" 2>/dev/null || true
  cp hs_err* run-$1/hs_err* "$R/" 2>/dev/null || true
  echo "$1 ended with $e"
  return $e
}
set +e
E=0
play metal "$LIB" || E=1
play opengl off || true
cat "$R"/times-*.txt
exit $E
