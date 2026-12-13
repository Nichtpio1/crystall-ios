#!/bin/bash
# A small static FFmpeg for iOS (arm64): only what turning an MKV or WebM video into an MP4 needs,
# without re-encoding it (Natives/CrystallRemux.m). Used for the Home background, since iOS can't
# play MKV. Reading MKV/WebM/MP4, writing MP4, and the H.264/HEVC decoders FFmpeg uses to work out
# the frame order. LGPL parts only.
#
#   build_ffmpeg_ios.sh <output dir>     -> <output dir>/include, <output dir>/lib/lib{avformat,avcodec,avutil}.a
#
# Never fails the build: without it Crystall is built as before and MKV backgrounds are refused
# with a message. Problems show up as an "FFmpeg" annotation on the run.

out=$1
version=7.1.1
url="https://ffmpeg.org/releases/ffmpeg-$version.tar.xz"

note() { echo "::notice title=FFmpeg::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
report() {
    local text
    text=$(printf '%s' "$2" | tail -c 3000 | sed -e 's/%/%25/g' -e 's/\r//g' | awk '{printf "%s%%0A", $0}')
    echo "::warning title=FFmpeg::$1%0A$text"
}
# No half-built folder may stay behind: the cache would keep it and never build again
give_up() {
    rm -rf "$out"
    report "$1, so MKV backgrounds are not in this build" "$2"
    exit 0
}

[ -n "$out" ] || { echo "usage: $0 <output dir>"; exit 0; }
command -v xcrun >/dev/null 2>&1 || { echo "FFmpeg: no Xcode tools here, skipped"; exit 0; }
mkdir -p "$out"
out=$(cd "$out" && pwd)
work=$(mktemp -d)

if ! curl -fsSL --retry 3 -o "$work/ffmpeg.tar.xz" "$url"; then give_up "could not download $url" ""; fi
sum=$(shasum -a 256 "$work/ffmpeg.tar.xz" | awk '{print $1}')
echo "FFmpeg $version source, sha256 $sum"
if ! tar -xf "$work/ffmpeg.tar.xz" -C "$work"; then give_up "could not unpack the source" ""; fi
cd "$work/ffmpeg-$version" || give_up "the source has no ffmpeg-$version folder" ""

sdk=$(xcrun --sdk iphoneos --show-sdk-path)
cc=$(xcrun --sdk iphoneos --find clang)
flags="-arch arm64 -miphoneos-version-min=14.0 -isysroot $sdk"

options=(
    --prefix="$out"
    --enable-cross-compile --target-os=darwin --arch=aarch64
    --cc="$cc" --sysroot="$sdk"
    --ar="$(xcrun --sdk iphoneos --find ar)" --ranlib="$(xcrun --sdk iphoneos --find ranlib)"
    --nm="$(xcrun --sdk iphoneos --find nm)" --strip="$(xcrun --sdk iphoneos --find strip)"
    --extra-cflags="$flags" --extra-ldflags="$flags"
    --enable-static --disable-shared --enable-pic
    --disable-programs --disable-doc --disable-debug --disable-network --disable-autodetect --disable-asm
    --disable-everything --disable-avdevice --disable-avfilter --disable-swscale --disable-swresample
    --enable-protocol=file
    --enable-demuxer=matroska,mov
    --enable-muxer=mp4,mov
    --enable-decoder=h264,hevc
    --enable-parser=h264,hevc,mpeg4video,aac,ac3,mpegaudio,flac,opus,vorbis,vp9,av1
)
# zlib (compressed MKV headers) if the SDK's works, else without
if ! log=$(./configure "${options[@]}" --enable-zlib 2>&1); then
    echo "$log" | tail -20
    if ! log=$(./configure "${options[@]}" 2>&1); then
        give_up "configure failed" "$(echo "$log" | tail -15)
$(tail -25 ffbuild/config.log 2>/dev/null)"
    fi
    note "built without zlib"
fi
echo "$log" | tail -40

if ! log=$(make -j"$(sysctl -n hw.ncpu)" 2>&1); then
    give_up "make failed" "$(echo "$log" | grep -E 'error|Error' | head -20)"
fi
if ! log=$(make install 2>&1); then give_up "make install failed" "$(echo "$log" | tail -15)"; fi
for lib in avformat avcodec avutil; do
    [ -f "$out/lib/lib$lib.a" ] || give_up "lib$lib.a is missing after the build" ""
done
rm -rf "$out/share" "$out/lib/pkgconfig"
echo "$version" > "$out/version.txt"
sizes=$(cd "$out/lib" && du -k lib*.a | awk '{printf "%s %s KB; ", $2, $1}')
note "FFmpeg $version built (source sha256 $sum): $sizes"
rm -rf "$work"
exit 0
