#!/bin/bash
# Builds imgui-java's native library (libimgui-java64.dylib) for iOS arm64.
#
# Mods that draw with imgui-java (Anubis and others) bring only Linux, macOS and Windows builds of
# it. The macOS one is unsigned, so on devices with TXM it only loads while StikDebug stays
# attached, and otherwise the game dies the moment it loads. Crystall ships this build inside the
# signed app and points imgui-java at it with -Dimgui.library.path (see JavaLauncher.m).
#
# The Java classes come with the mod, so the native side must match their version exactly.
#
# Usage: scripts/build_imgui_ios.sh <output dylib>
set -euo pipefail

VERSION=1.90.0
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
WORK="${RUNNER_TEMP:-/tmp}/imgui-java-ios"
JOBS="$(sysctl -n hw.ncpu)"
JDK="${JAVA_HOME_17_X64:-${JAVA_HOME_17_arm64:-$JAVA_HOME}}"

rm -rf "$WORK"
mkdir -p "$WORK"
cd "$WORK"

echo "== imgui-java $VERSION: sources"
git clone --quiet --depth 1 --branch "v$VERSION" https://github.com/SpaiR/imgui-java.git src
cd src
git submodule update --init --recursive --depth 1 || git submodule update --init --recursive

echo "== imgui-java $VERSION: generate the JNI code with its own build"
# imgui-java's generateLibs writes the JNI sources to /tmp/imgui/jni (generated code, its C++
# libraries, the FreeType switch in imconfig.h) and only then builds its macOS library. That last
# step needs a macOS FreeType we do not build, so it may fail: only the sources are needed here.
mkdir -p /tmp/imgui/dst
JAVA_HOME="$JDK" ./gradlew --no-daemon --quiet imgui-binding:generateLibs -Denvs=macos -Dfreetype=true || \
    echo "(imgui-java's own macOS build failed, as expected; using its generated sources)"
JNI_DIR=/tmp/imgui/jni
for needed in imgui.cpp imconfig.h misc/freetype/imgui_freetype.cpp; do
    test -f "$JNI_DIR/$needed" || { echo "error: imgui-java did not generate $needed"; ls "$JNI_DIR" | head -50; exit 1; }
done
grep -Eq '^[[:space:]]*#define IMGUI_ENABLE_FREETYPE' "$JNI_DIR/imconfig.h" || { echo "error: FreeType is not switched on in imconfig.h"; exit 1; }

echo "== FreeType for iOS"
FT_SRC="$WORK/freetype"
FT_BUILD="$WORK/freetype-build"
mkdir -p "$FT_SRC"
tar -xzf vendor/freetype-*.tar.gz -C "$FT_SRC" --strip-components=1
cmake -S "$FT_SRC" -B "$FT_BUILD" -G "Unix Makefiles" \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
    -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON \
    -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON > /dev/null
cmake --build "$FT_BUILD" -j "$JOBS" > /dev/null
FT_LIB="$(find "$FT_BUILD" -name 'libfreetype*.a' | head -1)"
test -f "$FT_LIB"

echo "== libimgui-java64.dylib for iOS"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos -f clang)"
CLANGXX="$(xcrun --sdk iphoneos -f clang++)"
TARGET=(-arch arm64 -isysroot "$SDK" -miphoneos-version-min=14.0)
INCLUDES=(-I"$JNI_DIR" -I"$JNI_DIR/misc/freetype" -I"$JNI_DIR/dirent"
          -I"$FT_SRC/include" -I"$FT_BUILD/include" -I"$JDK/include" -I"$JDK/include/darwin")
OBJ="$WORK/obj"
mkdir -p "$OBJ"

compile() {
    local src="$1" obj
    obj="$OBJ/$(echo "${src#$JNI_DIR/}" | tr '/' '_').o"
    case "$src" in
        *.c) "$CLANG" "${TARGET[@]}" -O2 -fPIC -c "$src" "${INCLUDES[@]}" -o "$obj" ;;
        *)   "$CLANGXX" "${TARGET[@]}" -O2 -fPIC -std=c++14 -c "$src" "${INCLUDES[@]}" -o "$obj" ;;
    esac
}
export -f compile
export CLANG CLANGXX JNI_DIR OBJ
export TARGET_STR="${TARGET[*]}" INCLUDES_STR="${INCLUDES[*]}"
# xargs runs the compiles in parallel; arrays do not survive export, so rebuild them there
find "$JNI_DIR" \( -name '*.cpp' -o -name '*.c' \) -print0 | \
    xargs -0 -n 1 -P "$JOBS" bash -c 'TARGET=($TARGET_STR); INCLUDES=($INCLUDES_STR); compile "$0"'

"$CLANGXX" "${TARGET[@]}" -dynamiclib -install_name @rpath/libimgui-java64.dylib \
    "$OBJ"/*.o "$FT_LIB" -lc++ -o "$OUT"
file "$OUT"
echo "== Done: $OUT"
