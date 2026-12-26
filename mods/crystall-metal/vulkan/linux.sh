#!/bin/bash
# Builds the engine for the picture tests on GitHub's Linux machines: linux.sh <folder for the library>
set -e
OUT="$1"
cd "$(dirname "$0")"
mkdir -p "$OUT/include"
sudo apt-get update -q >/dev/null
sudo apt-get install -y -q --no-install-recommends xvfb xauth imagemagick mesa-vulkan-drivers vulkan-validationlayers libvulkan-dev libshaderc-dev >/dev/null
curl -fsSL --retry 3 https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator/v3.2.1/include/vk_mem_alloc.h -o "$OUT/include/vk_mem_alloc.h"
FLAGS="-std=c++17 -O2 -g -fPIC -fvisibility=hidden -I$OUT/include -I$JAVA_HOME/include -I$JAVA_HOME/include/linux"
g++ $FLAGS -w -c memory.cpp -o "$OUT/memory.o" &
g++ $FLAGS -Wall -Wno-missing-field-initializers -c shaders.cpp -o "$OUT/shaders.o" &
g++ $FLAGS -Wall -Wno-missing-field-initializers -c engine.cpp -o "$OUT/engine.o"
wait
g++ -shared "$OUT"/*.o -o "$OUT/libcrystallvulkan.so" -lshaderc -ldl -lpthread
nm -D --undefined-only "$OUT/libcrystallvulkan.so" | grep -E " U (vk|vma|_ZN2cv)" && { echo "something is missing"; exit 1; }
nm -D --defined-only "$OUT/libcrystallvulkan.so" | grep -c Java_net_crystall_metal_CM_
