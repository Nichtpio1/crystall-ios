#!/bin/bash
# Builds the engine of the Crystall Metal mod (mods/crystall-metal/native) for iOS.
# metal_engine.sh <working folder> <iPhoneOS SDK> : makes <working folder>/libcrystallmetal.dylib
# SPIRV-Cross goes into the library; shaderc is the libshaderc.dylib that Crystall has anyway.
set -e
W="$1"
SDK="$2"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$HERE/mods/crystall-metal/native"
SPIRV_CROSS=vulkan-sdk-1.4.363.0
SHADERC=v2026.5
D="$W/metal-engine"
mkdir -p "$D/include/shaderc" "$D/o"
# SPIRV-Cross only changes with its version: kept in depends/prebuilt between builds
KEPT="$HERE/depends/prebuilt/spirv-cross"
STAMP="$SPIRV_CROSS 1 $(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
if [ "$(cat "$KEPT/stamp" 2>/dev/null)" = "$STAMP" ]; then
  mkdir -p "$D/spirv_cross"
  cp "$KEPT"/include/* "$D/spirv_cross/"
  cp "$KEPT"/o/*.o "$D/o/"
  HAVE=1
fi
[ -d "$D/spirv_cross" ] || git clone -q --depth 1 -b $SPIRV_CROSS https://github.com/KhronosGroup/SPIRV-Cross "$D/spirv_cross"
for h in shaderc env status visibility; do
  [ -s "$D/include/shaderc/$h.h" ] || curl -fsSL --retry 3 "https://raw.githubusercontent.com/google/shaderc/$SHADERC/libshaderc/include/shaderc/$h.h" -o "$D/include/shaderc/$h.h"
done
JH="${JAVA_HOME:-$(/usr/libexec/java_home)}"
FLAGS="-arch arm64 -isysroot $SDK -miphoneos-version-min=14.0 -std=c++17 -O2 -fvisibility=hidden"
FLAGS="$FLAGS -DSPIRV_CROSS_C_API_GLSL=1 -DSPIRV_CROSS_C_API_MSL=1"
pids=
[ -n "$HAVE" ] || for f in spirv_cross spirv_parser spirv_cross_parsed_ir spirv_cfg spirv_glsl spirv_msl spirv_cross_util spirv_cross_c; do
  clang++ $FLAGS -c "$D/spirv_cross/$f.cpp" -o "$D/o/$f.o" & pids="$pids $!"
done
OWN="-fobjc-arc -Wall -Wno-unguarded-availability-new -I$D/include -I$D -I$JH/include -I$JH/include/darwin"
clang++ $FLAGS $OWN -c "$SRC/crystall_metal.mm" -o "$D/o/engine.o" & pids="$pids $!"
clang++ $FLAGS $OWN -c "$SRC/translate.cpp" -o "$D/o/translate.o" & pids="$pids $!"
for p in $pids; do wait $p; done
if [ -z "$HAVE" ]; then
  rm -rf "$KEPT"
  mkdir -p "$KEPT/include" "$KEPT/o"
  cp "$D"/spirv_cross/*.h "$D"/spirv_cross/*.hpp "$KEPT/include/"
  cp "$D"/o/spirv_*.o "$KEPT/o/"
  echo "$STAMP" > "$KEPT/stamp"
fi
clang++ -arch arm64 -isysroot "$SDK" -miphoneos-version-min=14.0 -dynamiclib "$D"/o/*.o -o "$W/libcrystallmetal.dylib" \
  -install_name @rpath/libcrystallmetal.dylib -Wl,-rpath,@loader_path "$HERE/Natives/resources/Frameworks/libshaderc.dylib" \
  -framework Foundation -framework Metal -framework QuartzCore -framework UIKit
# The library calls itself by another name than its file in the app
NAME=$(otool -D "$HERE/Natives/resources/Frameworks/libshaderc.dylib" | tail -1)
install_name_tool -change "$NAME" @rpath/libshaderc.dylib "$W/libcrystallmetal.dylib"
otool -L "$W/libcrystallmetal.dylib"
nm -gU "$W/libcrystallmetal.dylib" | grep -c Java_net_crystall_metal_CM_

# Crystall GL (mods/crystall-gl): OpenGL drawn with Metal, for older versions of Minecraft. The same two tools go in
G="$HERE/mods/crystall-gl"
mkdir -p "$D/g"
python3 "$G/stubs.py" "$HERE/Natives/external/mesa/GL/glcorearb.h" "$D/g/stubs.cpp"
python3 "$G/pack.py" "$HERE/mods/crystall-shader/shaders" "$D/g/pack_text.inc"
OWN="-fobjc-arc -Wall -Wno-unguarded-availability-new -I$D/include -I$D -I$D/g -I$HERE/Natives/external/mesa"
pids=
clang++ $FLAGS $OWN -c "$G/native/gl.mm" -o "$D/g/gl.o" & pids="$pids $!"
clang++ $FLAGS $OWN -c "$G/native/glsl.cpp" -o "$D/g/glsl.o" & pids="$pids $!"
clang++ $FLAGS $OWN -c "$D/g/stubs.cpp" -o "$D/g/stubs.o" & pids="$pids $!"
for p in $pids; do wait $p; done
clang++ -arch arm64 -isysroot "$SDK" -miphoneos-version-min=14.0 -dynamiclib "$D"/g/*.o "$D"/o/spirv_*.o -o "$W/libcrystallgl.dylib" \
  -install_name @rpath/libcrystallgl.dylib -Wl,-rpath,@loader_path "$HERE/Natives/resources/Frameworks/libshaderc.dylib" \
  -framework Foundation -framework Metal -framework QuartzCore -framework UIKit -framework ImageIO -framework CoreGraphics
install_name_tool -change "$NAME" @rpath/libshaderc.dylib "$W/libcrystallgl.dylib"
otool -L "$W/libcrystallgl.dylib"
nm -gU "$W/libcrystallgl.dylib" | grep -c ' _gl[A-Z]'
