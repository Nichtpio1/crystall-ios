#!/usr/bin/env python3
"""Makes the sources for an older Minecraft out of those for 1.21.11: older.py <new folder> <version>
1.21.10 also fits 1.21.9, and 1.21.8 also 1.21.6 and 1.21.7. Every change must fit exactly once."""
import os, shutil, sys

out, version = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
shutil.rmtree(out, ignore_errors=True)
shutil.copytree(os.path.join(here, "src"), os.path.join(out, "src"))
MAIN = "src/main/java/net/crystall/bench/"

def change(path, *changes):
    p = os.path.join(out, path)
    s = open(p, encoding="utf-8").read()
    for old, new in changes:
        assert s.count(old) == 1, (path, old, s.count(old))
        s = s.replace(old, new)
    open(p, "w", encoding="utf-8", newline="\n").write(s)

change(MAIN + "Bench.java", ("import net.minecraft.world.rule.GameRules;\n", "import net.minecraft.world.GameRules;\n"))
change(MAIN + "Look.java",
    ("import net.minecraft.client.option.GameOptions;\n", "import net.minecraft.client.option.GameOptions;\nimport net.minecraft.client.option.GraphicsMode;\n"),
    ("return o.getCutoutLeaves();", "return o.getGraphicsMode();"),
    ("set(o.getCutoutLeaves(), fancy);", "set(o.getGraphicsMode(), fancy ? GraphicsMode.FANCY : GraphicsMode.FAST);"))
if version == "1.21.8":
    change(MAIN + "Bench.java", (".parseAndExecute(", ".executeWithPrefix("),
        ("client.disconnect(ClientWorld.QUITTING_MULTIPLAYER_TEXT);",
         "client.world.disconnect(ClientWorld.QUITTING_MULTIPLAYER_TEXT);\n        client.disconnectWithSavingScreen();\n        client.setScreen(new TitleScreen());"))
change("src/main/resources/fabric.mod.json", ('"~1.21.11"', '">=1.21.9 <=1.21.10"' if version == "1.21.10" else '">=1.21.6 <=1.21.8"'))
