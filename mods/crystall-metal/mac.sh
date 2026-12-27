#!/bin/bash
# The mod for Macs, with the engine for Apple's chips and Intel inside: mac.sh <folder for the jars> <folder that keeps the shader tools>
# In place of the first folder: tools or engine, for only those
set -e
R="$1"; T="$2"
cd "$(dirname "$0")"
J="$(sysctl -n hw.ncpu)"
ARCHS="-arch arm64 -arch x86_64"
if [ ! -f "$T/done" ]; then
  rm -rf "$T"; mkdir -p "$T/include" "$T/lib" "$T/cross"
  W="$(mktemp -d)"
  git clone -q --depth 1 -b v2026.5 https://github.com/google/shaderc "$W/shaderc"
  (cd "$W/shaderc" && python3 utils/git-sync-deps >/dev/null 2>&1)
  cmake -S "$W/shaderc" -B "$W/s" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" \
    -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON -DSPIRV_SKIP_EXECUTABLES=ON -DSPIRV_SKIP_TESTS=ON \
    -DENABLE_GLSLANG_BINARIES=OFF >/dev/null
  cmake --build "$W/s" --target shaderc_combined -j "$J" | tail -2
  cp -R "$W/shaderc/libshaderc/include/shaderc" "$T/include/"
  cp "$W/s/libshaderc/libshaderc_combined.a" "$T/lib/"
  git clone -q --depth 1 -b vulkan-sdk-1.4.363.0 https://github.com/KhronosGroup/SPIRV-Cross "$T/include/spirv_cross"
  for f in spirv_cross spirv_parser spirv_cross_parsed_ir spirv_cfg spirv_glsl spirv_msl spirv_cross_util spirv_cross_c; do echo $f; done \
    | xargs -P "$J" -I{} clang++ $ARCHS -mmacosx-version-min=13.0 -std=c++17 -O2 -fvisibility=hidden -DSPIRV_CROSS_C_API_GLSL=1 -DSPIRV_CROSS_C_API_MSL=1 \
      -c "$T/include/spirv_cross/{}.cpp" -o "$T/cross/{}.o"
  rm -rf "$W" "$T/include/spirv_cross/.git"
  touch "$T/done"
fi
[ "$R" = tools ] && exit 0  # the workflow keeps them
lipo -info "$T/lib/libshaderc_combined.a"
mkdir -p build/native-mac
clang++ $ARCHS -mmacosx-version-min=13.0 -std=c++17 -O2 -fobjc-arc -fvisibility=hidden -Wall -Wno-unguarded-availability-new -dynamiclib \
  -I"$T/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" native/crystall_metal.mm native/translate.cpp "$T"/cross/*.o \
  -o build/native-mac/libcrystallmetal.dylib "$T/lib/libshaderc_combined.a" -Wl,-dead_strip -Wl,-exported_symbol,'_Java_net_crystall_metal_*' -install_name @rpath/libcrystallmetal.dylib \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit -framework CoreGraphics
strip -x build/native-mac/libcrystallmetal.dylib
codesign --force --sign - build/native-mac/libcrystallmetal.dylib
otool -L build/native-mac/libcrystallmetal.dylib; lipo -info build/native-mac/libcrystallmetal.dylib; ls -l build/native-mac
# It has to run on a Mac that has nothing but macOS
otool -L build/native-mac/libcrystallmetal.dylib | grep -vE '^\S|/usr/lib/|/System/|@rpath/libcrystallmetal' && { echo "it needs something of this Mac"; exit 1; }
[ "$R" = engine ] && exit 0
mkdir -p "$R/mac"
# Minecraft 26.x comes without other names for its classes and needs Java 25
(
  cd ../crystall-metal-26
  J25="${JAVA_HOME_25_ARM64:-${JAVA_HOME_25_X64:-$JAVA_HOME}}"; P=build/play; export FABRIC=1
  for v in 26.1.2 26.2 26.3 26.4.1; do python3 test/play.py get $v; done
  python3 build.py build/agent.jar "$J25" $P/libraries --fabric "$OLDPWD/build/native-mac/libcrystallmetal.dylib" "$R/mac" \
    26.1=$P/versions/26.1.2.jar 26.2=$P/versions/26.2.jar 26.3=$P/versions/26.3.jar 26.4=$P/versions/26.4.1.jar
  # The versions between them get the same file: they must not ask for more (MetalAgent.unknown)
  for v in 26.1=26.1.2 26.1.1=26.1.2 26.4=26.4.1; do python3 test/play.py get ${v%=*}; python3 - $P/versions/${v%=*}.jar $P/versions/${v#*=}.jar <<'E'
import sys; sys.path.insert(0, "."); sys.dont_write_bytecode = True
import build
have = {l.split(" ")[0]: set(l.split(" ")) for l in build.known(sys.argv[2]).decode().splitlines()}
more = [w for l in build.known(sys.argv[1]).decode().splitlines() for w in l.split(" ") if w not in have.get(l.split(" ")[0], ())]
print(sys.argv[1], "fits" if not more else more); sys.exit(1 if more else 0)
E
  done
)
for v in 1.21.11 1.21.10 1.21.8; do
  S=
  [ $v = 1.21.11 ] || { python3 older.py "$PWD/build/older-$v" $v; S="-Pmc=$v -Psources=$PWD/build/older-$v"; }
  rm -f build/libs/*.jar
  gradle remapJar -q --console=plain -PmacLib="$PWD/build/native-mac" $S
  cp "$(ls build/libs/crystall-metal*.jar | grep -v sources | head -1)" "$R/mac/Crystall-Metal-Mac-$v.jar"
done
ls -l "$R/mac"
