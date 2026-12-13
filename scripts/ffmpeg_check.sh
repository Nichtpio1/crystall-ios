#!/bin/bash
# Decides whether Crystall is built with FFmpeg (depends/ffmpeg-ios, from build_ffmpeg_ios.sh) for
# turning MKV/WebM backgrounds into MP4: only if Natives/CrystallRemux.m compiles and links with it
# here. Then <build dir>/ffmpeg-ok.txt names the FFmpeg folder, and CMakeLists.txt uses it.
#
#   ffmpeg_check.sh <build dir> <iOS SDK> <source root>
#
# Never fails the build: without FFmpeg, CrystallRemux.m is built without it and refuses MKV with a message.

build=$1 sdk=$2 root=$3
ff="$root/depends/ffmpeg-ios"

note() { echo "::notice title=FFmpeg::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }
warn() { echo "::warning title=FFmpeg::$(echo "$*" | tr '\n' ' ' | cut -c1-900)"; }

mkdir -p "$build"
rm -f "$build/ffmpeg-ok.txt"
command -v xcrun >/dev/null 2>&1 || { echo "FFmpeg: no Xcode tools here, skipped"; exit 0; }
for lib in avformat avcodec avutil; do
    if [ ! -f "$ff/lib/lib$lib.a" ]; then
        echo "MKV and WebM backgrounds" >> "$build/left-out.txt"
        warn "no FFmpeg in this build (lib$lib.a missing): MKV backgrounds are refused with a message"
        exit 0
    fi
done

cat > "$build/remux-test.m" <<'EOF'
#import <Foundation/Foundation.h>
#import "CrystallRemux.h"
int main(void) {
    NSError *error;
    [CrystallRemux remux:@"/nonexistent.mkv" to:@"/nonexistent.mp4" progress:nil error:&error];
    return CrystallRemux.available ? 0 : 1;
}
EOF
if out=$(xcrun --sdk iphoneos clang -target arm64-apple-ios14.0 -isysroot "$sdk" -fobjc-arc -fcommon -ObjC \
    -DCRYSTALL_FFMPEG=1 -I"$ff/include" -I"$root/Natives" \
    "$root/Natives/CrystallRemux.m" "$build/remux-test.m" -o "$build/remux-test" \
    -L"$ff/lib" -lavformat -lavcodec -lavutil -lz -framework Foundation 2>&1); then
    echo "$out"
    echo "$ff" > "$build/ffmpeg-ok.txt"
    note "MKV/WebM backgrounds included (FFmpeg $(cat "$ff/version.txt" 2>/dev/null))"
else
    echo "$out"
    echo "MKV and WebM backgrounds" >> "$build/left-out.txt"
    warn "CrystallRemux.m does not build with FFmpeg, MKV backgrounds are refused with a message: $(echo "$out" | grep -m4 -iE 'error|undefined' | tr '\n' ' ')"
fi
exit 0
