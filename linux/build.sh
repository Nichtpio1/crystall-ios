#!/usr/bin/env bash
# Made on GitHub by .github/workflows/linux.yml
# Makes Crystall for Linux: linux/build.sh <output folder> <version> <folder that keeps SDL and FFmpeg>
set -e
HERE=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; OUT=$(cd "$1" && pwd) VERSION=$2 KEEP=$3
CPU=$(uname -m); [ "$CPU" = aarch64 ] && NET=linux-arm64 || NET=linux-x64
DIR="$OUT/Crystall.AppDir"; rm -rf "$DIR"; mkdir -p "$DIR/usr/bin"
bash "$HERE/native/build.sh" "$KEEP" "$OUT/libcrystallplay.so" & A=$!
# With .NET inside: nothing else to install
dotnet publish "$HERE" -c Release -r $NET --self-contained -p:Version=$VERSION -p:DebugType=none -o "$DIR/usr/bin" -v q -nologo & B=$!
wait $A; wait $B
cp "$OUT/libcrystallplay.so" "$DIR/usr/bin/"
mkdir -p "$DIR/usr/share/licenses"; cp "$KEEP"/LICENSE-* "$HERE/../LICENSE" "$DIR/usr/share/licenses/"
cp "$HERE/Assets/Crystall.png" "$DIR/crystall.png"; ln -sf crystall.png "$DIR/.DirIcon"
cat > "$DIR/crystall.desktop" <<D
[Desktop Entry]
Type=Application
Name=Crystall
Comment=Your worlds, mods and games from Crystall on an iPhone, iPad or Android device
Exec=crystall
Icon=crystall
Categories=Game;
StartupWMClass=crystall
X-AppImage-Version=$VERSION
D
printf '#!/bin/sh\nexec "$(dirname "$(readlink -f "$0")")/usr/bin/crystall" "$@"\n' > "$DIR/AppRun"; chmod +x "$DIR/AppRun" "$DIR/usr/bin/crystall"
# The runtime inside needs nothing of the system, not even libfuse2
[ -f "$KEEP/appimagetool" ] || { curl -fsSL -o "$KEEP/appimagetool" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$CPU.AppImage"; chmod +x "$KEEP/appimagetool"; }
ARCH=$CPU "$KEEP/appimagetool" --appimage-extract-and-run --no-appstream "$DIR" "$OUT/Crystall-$CPU.AppImage" > "$OUT/tool.log" 2>&1 || { cat "$OUT/tool.log"; exit 1; }
ls -la "$OUT"/*.AppImage
