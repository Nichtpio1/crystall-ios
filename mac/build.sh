#!/usr/bin/env bash
# Makes Crystall for Mac: mac/build.sh <folder> <version>. Needs Xcode 26 for Liquid Glass; runs on macOS 14 and newer
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
OUT=$(cd "$1" && pwd)
APP="$OUT/Crystall.app" SDK=$(xcrun --sdk macosx --show-sdk-path)
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# The glass icon, and a plain one for older systems
xcrun actool "$HERE/Crystall.icon" --compile "$APP/Contents/Resources" --app-icon Crystall --output-partial-info-plist "$OUT/icon.plist" \
  --platform macosx --target-device mac --minimum-deployment-target 14.0 --enable-on-demand-resources NO --output-format human-readable-text
ls -la "$APP/Contents/Resources"
[ -f "$APP/Contents/Resources/Assets.car" ] && [ -f "$APP/Contents/Resources/Crystall.icns" ]
PICTURE="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
mkdir -p "$OUT/icon"
sips -s format png "$APP/Contents/Resources/Crystall.icns" --out "$OUT/icon/icon-old.png" > /dev/null || true
for look in Default Dark TintedDark ClearLight; do
  "$PICTURE" "$HERE/Crystall.icon" --export-image --output-file "$OUT/icon/icon-$look.png" --platform macOS --rendition $look --width 1024 --height 1024 --scale 1 || true
done
make_one() {
  local arch=$1 objects="$OUT/objects-$1"
  mkdir -p "$objects"
  for f in "$HERE/MacLink.m" "$HERE"/../Natives/pclink/{link,link_client,known,invite}.m; do
    clang -c -arch "$arch" -mmacosx-version-min=14.0 -isysroot "$SDK" -O2 -Wall -Wno-unguarded-availability-new -fobjc-arc "$f" -o "$objects/$(basename "$f" .m).o"
  done
  swiftc -O -wmo -swift-version 5 -parse-as-library -module-name Crystall -target "$arch-apple-macos14.0" -sdk "$SDK" -import-objc-header "$HERE/Bridge.h" \
    "$HERE"/Sources/*.swift "$objects"/*.o -framework Security -framework ImageIO -framework CoreGraphics -o "$OUT/Crystall-$arch"
}
make_one arm64 & A=$!
make_one x86_64 & B=$!
wait $A; wait $B
lipo -create "$OUT/Crystall-arm64" "$OUT/Crystall-x86_64" -output "$APP/Contents/MacOS/Crystall"
cp "$HERE"/../Natives/resources/report.{html,js} "$APP/Contents/Resources/"
cp "$HERE/../website/sky.jpg" "$APP/Contents/Resources/sky.jpg"
cp "$HERE/../LICENSE" "$APP/Contents/Resources/LICENSE" 2>/dev/null || true
sed "s/VERSION/$2/g" "$HERE/Info.plist" > "$APP/Contents/Info.plist"
# Not signed by Apple: that costs money every year. This signature only says that the app is whole
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
