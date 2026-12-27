#!/bin/bash
# Used by .github/workflows/metal.yml: builds Crystall GL and plays old versions of Minecraft with it.
# test.sh <folder for the results> <versions, with commas>
R="$1"
cd "$(dirname "$0")"
bash ../crystall-metal/test-tools.sh "$HOME/metal-tools"
B="$HOME/metal-tools"
mkdir -p build
python3 stubs.py ../../Natives/external/mesa/GL/glcorearb.h build/stubs.cpp || exit 1
python3 pack.py ../crystall-shader/shaders build/pack_text.inc || exit 1
F="-std=c++17 -O2 -mmacosx-version-min=13.0 -arch $(uname -m) -I$B/include -I../../Natives/external/mesa -Inative -Ibuild -Wno-unguarded-availability-new"
clang++ $F -Wall -fobjc-arc -ferror-limit=200 -c native/gl.mm -o build/gl.o 2> "$R/compile.txt" & A=$!
clang++ $F -Wall -ferror-limit=200 -c native/glsl.cpp -o build/glsl.o 2> "$R/compile-glsl.txt" & C=$!
clang++ $F -c build/stubs.cpp -o build/stubs.o 2> "$R/compile-stubs.txt" & D=$!
X=0; wait $A || X=1; wait $C || X=1; wait $D || X=1
grep -h "error" "$R"/compile*.txt | head -60
[ $X = 0 ] || exit 1
clang++ -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 build/gl.o build/glsl.o build/stubs.o -o build/libcrystallgl.dylib -install_name "$PWD/build/libcrystallgl.dylib" \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit -framework ImageIO -framework CoreGraphics || exit 1
export MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore
E=0
for v in ${2//,/ }; do
  python3 test/play.py "$v" "$R/$v" > "$R/game-$v.full" 2>&1 || E=1
  # The same message three times is enough
  awk '{k = $0; gsub(/0x[0-9a-f]+|[0-9]+/, "#", k)} ++seen[k] <= 3' "$R/game-$v.full" > "$R/game-$v.txt"; rm "$R/game-$v.full"
  for f in "$R/$v"/*.png; do [ -f "$f" ] && sips -s format jpeg -s formatOptions 80 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"; done
  cp build/play/run-$v/crash-reports/* build/play/run-$v/hs_err* "$R/" 2>/dev/null
  echo "== $v"; grep -hE "\[Shim\] (TIME|NOT|MESSAGE|GLFW)|\[Test\]|\[CrystallGL\]|FAILED|ended with" "$R/game-$v.txt" | cut -c1-300 | head -60
done
exit $E
