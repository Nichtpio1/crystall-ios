#!/bin/bash
# Only for the test build: does the mod compile for an older Minecraft, and which names does that version offer where it does not?
# port.sh <folder for the results> <version>
R="$1"
cd "$(dirname "$0")"
python3 older.py "$PWD/build/older" "$2" || exit 1
gradle remapJar compileGametestJava -Pmc="$2" -Psources="$PWD/build/older" --console=plain > "$R/compile.txt" 2>&1
E=$?
JAR=$(find ~/.gradle/caches/fabric-loom .gradle -name "minecraft-*.jar" | grep -v sources | xargs ls -S | grep -E "merged|client" | head -1)
echo "$JAR"
unzip -Z1 "$JAR" '*.class' | sed 's/\.class$//' > /tmp/names
for w in $(grep -rhoE '^import (net\.minecraft|com\.mojang)[A-Za-z0-9_.]+' src/main/java src/gametest/java | sed 's/import //' | sort -u) $(grep -rhoE '^import (net\.minecraft|com\.mojang)[A-Za-z0-9_.]+' src/main/java/net/crystall/metal/mixin | sed 's/import //' | sort -u); do
  f=${w//.//}
  if grep -qx "$f" /tmp/names; then javap -p -cp "$JAR" "$w" | grep -v '^Compiled'; else echo "== no $w: $(grep -i "/$(basename $f | cut -c1-9)" /tmp/names | head -5 | tr '\n' ' ')"; fi
done > "$R/api.txt"
cp build/libs/*.jar "$R/" 2>/dev/null
exit $E
