#!/bin/bash
# build.sh <folder with javac and jar> <jar to make>: plain Java 8, nothing of Minecraft is needed
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"; W="$(mktemp -d)"
mkdir -p "$(dirname "$2")"
"$1/javac" -encoding UTF-8 -d "$W" $(find "$HERE/stub" "$HERE/src" -name '*.java')
rm -rf "$W/net/fabricmc"
cp "$HERE/src/fabric.mod.json" "$W/"
"$1/jar" -cf "$2" -C "$W" .
rm -rf "$W"
