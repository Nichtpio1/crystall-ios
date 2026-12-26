#!/usr/bin/env bash
# Makes libcrystallplay.so with SDL and FFmpeg inside: linux/native/build.sh <folder that keeps the built libraries> <output>
set -e
KEEP=$1 OUT=$2 HERE=$(cd "$(dirname "$0")" && pwd)
if [ ! -f "$KEEP/done" ]; then
  rm -rf "$KEEP"; mkdir -p "$KEEP"; KEEP=$(cd "$KEEP" && pwd); W=$(mktemp -d)
  git clone -q --depth 1 -b release-3.4.22 https://github.com/libsdl-org/SDL "$W/sdl" &
  git clone -q --depth 1 -b n8.1.4 https://github.com/FFmpeg/FFmpeg "$W/ffmpeg" &
  wait
  # The desktop's own libraries (Wayland, X11, PipeWire, Pulse) are looked for when it runs
  cmake -S "$W/sdl" -B "$W/s" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$KEEP" -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_CAMERA=OFF -DSDL_GPU=OFF > "$W/sdl.log" || { tail -30 "$W/sdl.log"; exit 1; }
  grep -E "SDL_(WAYLAND|X11|PIPEWIRE|PULSEAUDIO|ALSA|LIBUDEV)|Video drivers|Audio drivers|video|audio" "$W/sdl.log" | head -20
  cmake --build "$W/s" -j"$(nproc)" --target install > "$W/sdl.log" 2>&1 || { tail -30 "$W/sdl.log"; exit 1; }
  # Only what a stream needs: no patents of others, no programs, LGPL
  (cd "$W/ffmpeg" && ./configure --prefix="$KEEP" --disable-everything --disable-programs --disable-doc --disable-network --disable-autodetect --disable-avdevice --disable-avfilter \
    --disable-swscale --disable-swresample --enable-pic --disable-shared --enable-static --enable-decoder=h264 --enable-parser=h264 --enable-encoder=aac --enable-muxer=mp4 --enable-protocol=file > ff.log || { tail -20 ff.log ffbuild/config.log; exit 1; }
    make -j"$(nproc)" install > ff.log 2>&1 || { tail -30 ff.log; exit 1; })
  cp "$W/sdl/LICENSE.txt" "$KEEP/LICENSE-SDL"; cp "$W/ffmpeg/COPYING.LGPLv2.1" "$KEEP/LICENSE-FFmpeg"
  rm -rf "$W"; touch "$KEEP/done"
fi
export PKG_CONFIG_PATH="$KEEP/lib/pkgconfig"
gcc -std=gnu17 -O2 -fPIC -shared -fvisibility=hidden -Wall -Wextra -Wno-missing-field-initializers "$HERE/play.c" -o "$OUT" $(pkg-config --cflags sdl3 libavformat libavcodec libavutil) \
  -Wl,--exclude-libs,ALL -Wl,--no-undefined -Wl,-Bsymbolic -Wl,--gc-sections $(pkg-config --static --libs sdl3 libavformat libavcodec libavutil) -lm -lpthread -ldl
strip --strip-unneeded "$OUT"
ls -la "$OUT"; ldd "$OUT"
