#!/bin/bash
# Collects the two mods that travel inside the Crystall mod: inside.sh <folder>
# Crystall Metal is built from ../crystall-metal. Bobby is by Johni0702 (github.com/Johni0702/bobby, LGPL-3.0), unchanged.
set -e
mkdir -p "$1"; TO="$(cd "$1" && pwd)"
cd "$(dirname "$0")"
curl -fsSL "https://cdn.modrinth.com/data/M08ruV16/versions/ZwOXWoVI/bobby-5.2.11.1%2Bmc1.21.11.jar" -o "$TO/bobby.jar"
echo "4a691e6601936baf0e1e6fdc7b041caba315e66c75b08424c500a1903cb225d822a633ac565337f2f14bccfee851eb0c5ad672a2277c205ea00ca187ae762835  $TO/bobby.jar" | sha512sum -c - >/dev/null
unzip -p "$TO/bobby.jar" fabric.mod.json | head -60
cd ../crystall-metal
gradle remapJar -Pnested=true --console=plain
cp build/libs/crystall-metal-0.1.0.jar "$TO/crystall-metal.jar"
