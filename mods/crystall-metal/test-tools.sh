#!/bin/bash
# The shader tools for the picture tests on a Mac: test-tools.sh <folder>. Homebrew compiles them (and even its own
# CMake, half an hour) on Intel Macs; this uses the CMake that is there, and the workflow keeps the folder.
set -e
T="$1"
[ -f "$T/done" ] && exit 0
rm -rf "$T"; mkdir -p "$T/include" "$T/lib"
W="$(mktemp -d)"
J="$(sysctl -n hw.ncpu)"
git clone -q --depth 1 -b v2026.5 https://github.com/google/shaderc "$W/shaderc"
(cd "$W/shaderc" && python3 utils/git-sync-deps >/dev/null 2>&1)
cmake -S "$W/shaderc" -B "$W/s" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON \
  -DSHADERC_SKIP_COPYRIGHT_CHECK=ON -DSPIRV_SKIP_EXECUTABLES=ON -DSPIRV_SKIP_TESTS=ON -DENABLE_GLSLANG_BINARIES=OFF \
  -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-force_load,$W/s/third_party/spirv-tools/source/libSPIRV-Tools.a" >/dev/null
cmake --build "$W/s" --target shaderc_shared -j "$J" | tail -2
cp -R "$W/shaderc/libshaderc/include/shaderc" "$T/include/"
cp -a "$W"/s/libshaderc/libshaderc_shared*.dylib "$T/lib/"
# Minecraft 26.4 asks this library for functions of SPIRV-Tools too
nm -gU "$T/lib/libshaderc_shared.dylib" | grep _spvSoftwareVersionString
git clone -q --depth 1 -b vulkan-sdk-1.4.363.0 https://github.com/KhronosGroup/SPIRV-Cross "$W/cross"
cmake -S "$W/cross" -B "$W/c" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DCMAKE_INSTALL_PREFIX="$T" \
  -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_CLI=OFF >/dev/null
cmake --build "$W/c" --target install -j "$J" | tail -1
rm -rf "$W"
ls "$T/lib"
touch "$T/done"
