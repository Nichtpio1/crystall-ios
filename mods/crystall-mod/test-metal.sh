#!/bin/bash
# The engine of Crystall Metal for the test on a Mac (the same as in ../crystall-metal/test.sh)
set -e
cd "$(dirname "$0")"
bash ../crystall-metal/test-tools.sh "$HOME/metal-tools"
B="$HOME/metal-tools"; N=../crystall-metal/native
mkdir -p build/native
clang++ -std=c++17 -O2 -fobjc-arc -Wno-unguarded-availability-new -dynamiclib -arch "$(uname -m)" -mmacosx-version-min=13.0 \
  -I"$B/include" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  $N/crystall_metal.mm $N/translate.cpp -o build/native/libcrystallmetal.dylib \
  -L"$B/lib" -Wl,-rpath,"$B/lib" -lshaderc_shared \
  -lspirv-cross-c -lspirv-cross-msl -lspirv-cross-hlsl -lspirv-cross-cpp -lspirv-cross-reflect -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core \
  -framework Foundation -framework Metal -framework QuartzCore -framework AppKit
