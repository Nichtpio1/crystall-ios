#!/usr/bin/env python3
"""Only for the test build: starts plain Minecraft (from Mojang's servers) on Crystall GL and plays by itself.

play.py <version> <results folder>
"""
import gzip, json, os, re, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
BUILD = os.path.join(HERE, "..", "build")
source = open(os.path.join(HERE, "..", "..", "crystall-metal-26", "test", "play.py"), encoding="utf-8").read()
mojang = {"__file__": os.path.join(HERE, "play.py"), "__name__": "mojang"}
exec(compile(source[:source.index("def main():")], "mojang", "exec"), mojang)
WORK = mojang["WORK"]


def nbt(v):
    """Payload and type number: bool byte, int, ("l", n) long, str, dict"""
    if isinstance(v, bool):
        return 1, struct.pack(">b", v)
    if isinstance(v, int):
        return 3, struct.pack(">i", v)
    if isinstance(v, tuple):
        return 4, struct.pack(">q", v[1])
    if isinstance(v, str):
        b = v.encode()
        return 8, struct.pack(">H", len(b)) + b
    out = b""
    for k, x in v.items():
        t, p = nbt(x)
        out += struct.pack(">bH", t, len(k)) + k.encode() + p
    return 10, out + b"\0"


def world(folder, data=2230):
    os.makedirs(folder, exist_ok=True)
    level = {"Data": {
        "DataVersion": data, "version": 19133, "LevelName": "test", "generatorName": "default", "generatorVersion": 1, "generatorOptions": {} if data > 1444 else "",
        "RandomSeed": ("l", 7), "GameType": 1, "allowCommands": True, "initialized": False, "hardcore": False, "Difficulty": True, "MapFeatures": True,
        "Time": ("l", 6000), "DayTime": ("l", 5000), "LastPlayed": ("l", 1600000000000), "SpawnX": 0, "SpawnY": 90, "SpawnZ": 0,
        "Version": {"Id": data, "Name": "1.15.2", "Snapshot": False},
        "GameRules": {"doDaylightCycle": "false", "doMobSpawning": "false", "doWeatherCycle": "false", "sendCommandFeedback": "false", "commandBlockOutput": "false"}}}
    open(os.path.join(folder, "level.dat"), "wb").write(gzip.compress(b"\x0a\0\0" + nbt(level)[1]))


def script(new, out, asks=False, wait=14):
    s = ["focus", "wait %d" % wait, "save %s/01-title.png" % out]
    if not new:
        s += ["click 640 276", "wait 2", "save %s/02-worlds.png" % out, "click 640 136", "wait 0.5", "click 482 556"]
        if asks:
            s += ["wait 1.5", "click 798 272"]  # "I know what I'm doing!"
        s += ["wait 6", "save %s/02-loading.png" % out]
    s += ["ingame", "wait 20", "save %s/03-spawn.png" % out]

    def command(*lines):
        for c in lines:
            s.extend(["key 84", "wait 0.3", "text /" + c, "key 257", "wait 0.3"])
    command("time set 5000", "execute at @s run tp @s ~ ~2 ~ 30 0", "summon cow ^-2 ^0.5 ^5 {NoAI:1b,NoGravity:1b}", "summon sheep ^ ^0.5 ^5 {NoAI:1b,NoGravity:1b,Color:14b}",
            "setblock ^2 ^1 ^5 red_stained_glass", "setblock ^3 ^1 ^6 glowstone", "setblock ^1 ^2 ^6 enchanting_table", "setblock ^-1 ^1 ^5 chest", "give @s diamond_sword",
            "enchant @s sharpness")
    s += ["wait 3", "save %s/04-things.png" % out, "time things"]
    s += ["key 69", "wait 1.5", "save %s/05-inventory.png" % out, "key 256", "wait 0.5", "key 292", "wait 1.5", "save %s/06-f3.png" % out, "key 292"]
    command("time set 18000")
    s += ["wait 2", "save %s/07-night.png" % out]
    command("time set 5000", "weather rain")
    s += ["wait 6", "save %s/08-rain.png" % out]
    command("weather clear", "gamemode spectator", "execute at @s run tp @s ~ ~40 ~ 30 25")
    s += ["wait 15", "save %s/09-above.png" % out, "time above"]
    command("execute in minecraft:the_nether run tp @s 0 70 0 0 10")
    s += ["wait 15", "save %s/10-nether.png" % out]
    command("execute in minecraft:the_end run tp @s 60 75 0 90 10")
    s += ["wait 12", "save %s/11-end.png" % out, "wait 1", "quit"]
    return s


def script_old(number, out):
    """Before 1.13: other names, no ^, no way into the Nether by a command"""
    s = ["focus", "wait 14", "save %s/01-title.png" % out, "click 640 276", "wait 2", "save %s/02-worlds.png" % out, "click 640 136" if number >= (1, 8) else "click 640 286", "wait 0.5", "click 482 556", "ingame", "wait 25", "save %s/03-spawn.png" % out]

    def command(*lines):
        for c in lines:
            s.extend(["key 84", "wait 0.4", "text /" + c, "key 257", "wait 0.4"])
    cow, sheep = ("cow", "sheep") if number >= (1, 11) else ("Cow", "Sheep")
    command("time set 5000", "gamemode 1", "tp Test ~ ~12 ~ 0 20" if number >= (1, 8) else "tp Test ~ ~12 ~", "setblock ~ ~-1 ~ glass", "setblock ~ ~-1 ~5 stone", "setblock ~-2 ~-1 ~5 stone",
            "summon %s ~-2 ~ ~5 {NoAI:1b}" % cow, "summon %s ~ ~ ~5 {NoAI:1b,Color:14b}" % sheep, "setblock ~2 ~ ~5 stained_glass 14", "setblock ~3 ~ ~6 glowstone", "setblock ~1 ~1 ~6 enchanting_table",
            "setblock ~-1 ~1 ~6 chest", "give Test diamond_sword", "enchant Test 16 1")
    s.extend(["wait 3", "save %s/04-things.png" % out, "time things", "key 69", "wait 1.5", "save %s/05-inventory.png" % out, "key 256", "wait 0.5", "key 292", "wait 1.5", "save %s/06-f3.png" % out, "key 292"])
    command("time set 18000")
    s.extend(["wait 2", "save %s/07-night.png" % out])
    command("time set 5000", "weather rain")
    s.extend(["wait 6", "save %s/08-rain.png" % out])
    command("weather clear", "setblock ~ ~39 ~ glass", "tp Test ~ ~40 ~ 30 25" if number >= (1, 8) else "tp Test ~ ~40 ~")
    s.extend(["wait 15", "save %s/09-above.png" % out, "time above", "wait 1", "quit"])
    return s


def script_ancient(version, out):
    """Before 1.6: hardly any commands, and before 1.3 none. Look at what is there"""
    slots = version.startswith("a") or version.startswith(("b1.0", "b1.1", "b1.2"))  # five buttons, not a list
    s = ["focus", "wait 25", "save %s/01-title.png" % out, "click 640 276", "wait 3", "save %s/02-worlds.png" % out]
    s += ["click 640 126"] if slots else ["click 640 286", "wait 0.5", "click 482 556"]
    s += ["ingame", "wait 30", "save %s/03-spawn.png" % out, "time things", "key 69", "wait 2", "save %s/04-inventory.png" % out, "key 256", "wait 1",
          "key 292", "wait 2", "save %s/05-f3.png" % out, "key 292", "wait 1", "key 294", "wait 2", "save %s/06-behind.png" % out, "key 256", "wait 2",
          "save %s/07-menu.png" % out, "quit"]
    return s


def script_first(out):
    """Before Alpha: Infdev has a title screen with five worlds, Classic and before start in a world"""
    s = ["focus", "wait 25", "save %s/01-start.png" % out]
    s += ["click 640 276", "wait 3", "save %s/02-clicked.png" % out, "click 640 126", "wait 30", "save %s/03-world.png" % out]
    s += ["click 640 320", "wait 3", "time things", "save %s/04-playing.png" % out, "hold 87", "wait 2", "release 87", "hold 32", "wait 0.3", "release 32",
          "save %s/05-walked.png" % out, "key 292", "wait 2", "save %s/06-f3.png" % out, "key 292", "key 69", "wait 2", "save %s/07-inventory.png" % out,
          "key 256", "wait 3", "save %s/08-escape.png" % out, "quit"]
    return s


def ancient(version, info, paths, game, number):
    """The command for Minecraft before 1.6, as Crystall starts it: Java 8, with AWT that draws into memory"""
    java8 = next(os.environ[n] for n in ("JAVA_HOME_8_ARM64", "JAVA_HOME_8_arm64", "JAVA_HOME_8_X64") if os.environ.get(n))
    tool = os.path.join(WORK, "start")
    os.makedirs(tool, exist_ok=True)
    asm = next((p for p in paths if "asm-all" in p), None)
    if not asm:  # rd-20090515 names none
        asm = mojang["fetch"]("https://libraries.minecraft.net/org/ow2/asm/asm-all/4.1/asm-all-4.1.jar", os.path.join(WORK, "libraries", "asm-all-4.1.jar"))
        paths = [*paths, asm]
    subprocess.run([os.path.join(java8, "bin", "javac"), "-nowarn", "-d", tool, "-cp", asm, os.path.join(HERE, "Start.java"),
                    os.path.join(HERE, "..", "..", "..", "JavaApp", "src", "launcher", "net", "kdt", "pojavlaunch", "PojavClassLoader.java")], check=True)
    jar = os.path.join(tool, "start.jar")
    open(os.path.join(tool, "manifest"), "w").write("Premain-Class: crystalltest.Start\nCan-Retransform-Classes: true\n")
    subprocess.run([os.path.join(java8, "bin", "jar"), "cfm", jar, os.path.join(tool, "manifest"), "-C", tool, "crystalltest", "-C", tool, "net"], check=True)
    cacio = os.path.join(HERE, "..", "..", "..", "JavaApp", "libs", "caciocavallo")
    boot = os.pathsep.join(os.path.join(cacio, n) for n in sorted(os.listdir(cacio)) if n.endswith(".jar"))
    return [os.path.join(java8, "bin", "java"), "-Xbootclasspath/p:" + boot, "-javaagent:" + jar, "-Djava.awt.headless=false", "-Djava.util.Arrays.useLegacyMergeSort=true", "-Dcacio.managed.screensize=1024x640",
            "-Dawt.toolkit=net.java.openjdk.cacio.ctc.CTCToolkit", "-Djava.awt.graphicsenv=net.java.openjdk.cacio.ctc.CTCGraphicsEnvironment",
            *(["-Djava.awt.headless=true"] if version.startswith("rd-") else [])], [jar, *paths]


def online(url):
    import urllib.request
    return json.loads(urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "crystall-test"}), timeout=60).read())


def modrinth(game, slug, folder, query="", oldest=False):
    versions = online("https://api.modrinth.com/v2/project/%s/version%s" % (slug, query)) or online("https://api.modrinth.com/v2/project/%s/version" % slug)
    if oldest:
        versions = versions[-1:]
    best = next((x for x in versions if x["version_type"] == "release"), versions[0])
    f = next((f for f in best["files"] if f["primary"]), best["files"][0])
    print("[Test]", slug, best["version_number"])
    mojang["fetch"](f["url"], os.path.join(game, folder, f["filename"].replace(" ", "_")))
    return f["filename"].replace(" ", "_")


PACKS = {"iris": "makeup-ultra-fast-shaders", "optifine": "makeup-ultra-fast-shaders", "bsl": "bsl-shaders", "complementary": "complementary-reimagined"}
OPTIFINE = {"1.7.10": "E7", "1.8.9": "M5", "1.12.2": "G5", "1.13.2": "G5", "1.14.4": "G5", "1.15.2": "G6", "1.16.5": "G8"}


def old_classes():
    """Crystall's own additions to LWJGL 2's classes, compiled: a folder for the front of the classpath"""
    out, root = os.path.join(WORK, "old-classes"), os.path.join(HERE, "..", "..", "..", "JavaApp")
    os.makedirs(out, exist_ok=True)
    libs = os.path.join(root, "libs", "lwjgl")
    # For Java 8, which Minecraft before 1.6 is started with
    subprocess.run([os.path.join(os.environ["JAVA_HOME"], "bin", "javac"), "-nowarn", "-implicit:none", "--release", "8", "-d", out, "-cp", os.pathsep.join(os.path.join(d, n) for d in (libs, os.path.join(root, "libs", "caciocavallo")) for n in os.listdir(d)),
                    *[os.path.join(root, "src", "lwjgl", "org", "lwjgl", n + ".java") for n in ("opengl/ARBVertexShader", "opengl/ARBOcclusionQuery", "input/InfdevMouse")]], check=True)
    return out


def optifine(version, game, client, pack):
    """OptiFine from its own page, put into a copy of the game's jar: (the new jar, more of the classpath)"""
    import urllib.request, zipfile
    name = "OptiFine_%s_HD_U_%s.jar" % (version, OPTIFINE[version])
    installer = os.path.join(WORK, name)
    if not os.path.exists(installer):
        ask = lambda url: urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 crystall-test"}), timeout=120).read()
        page = ask("https://optifine.net/adloadx?f=" + name).decode("utf-8", "replace")
        open(installer, "wb").write(ask("https://optifine.net/" + re.search(r"downloadx\?f=[^'\"]+", page).group(0).replace("&amp;", "&")))
    changed, whole = os.path.join(WORK, "changed-" + name), os.path.join(WORK, "whole-" + name)
    subprocess.run([os.path.join(os.environ["JAVA_HOME"], "bin", "java"), "-cp", installer, "optifine.Patcher", client, installer, changed], check=True)
    # Signed by Mojang: not with other classes next to them, so without the signature
    with zipfile.ZipFile(whole, "w", zipfile.ZIP_DEFLATED) as z, zipfile.ZipFile(changed) as new, zipfile.ZipFile(client) as old:
        done = set()
        for source in (new, old):
            names = source.namelist()
            # From 1.13 on there is a copy for Forge and one for the game itself
            for n in sorted(names, key=lambda n: not n.startswith("notch/")):
                to = n.removeprefix("notch/")
                if n.endswith("/") or n.startswith(("META-INF/", "srg/")) or to in done:
                    continue
                done.add(to)
                z.writestr(to, source.read(n))
    file = modrinth(game, pack, "shaderpacks", "?game_versions=%%5B%%22%s%%22%%5D" % version)
    open(os.path.join(game, "optionsshaders.txt"), "w").write("shaderPack=%s\n" % file)
    print("[Test]", name)
    return whole


def fabric(version, game, pack):
    """Fabric with Sodium, Iris and one shader pack: (main class, more of the classpath)"""
    loader = online("https://meta.fabricmc.net/v2/versions/loader/" + version)[0]["loader"]["version"]
    profile = online("https://meta.fabricmc.net/v2/versions/loader/%s/%s/profile/json" % (version, loader))
    paths = []
    for lib in profile["libraries"]:
        group, name, v = lib["name"].split(":")[:3]
        path = "%s/%s/%s/%s-%s.jar" % (group.replace(".", "/"), name, v, name, v)
        paths.append(mojang["fetch"](lib["url"] + path, os.path.join(WORK, "libraries", path)))

    only = "?loaders=%%5B%%22fabric%%22%%5D&game_versions=%%5B%%22%s%%22%%5D" % version
    for slug in ("sodium", "iris"):
        modrinth(game, slug, "mods", only)
    # The Iris of 1.16 and 1.17 is from 2022 and cannot do what packs ask for today
    pack = modrinth(game, pack, "shaderpacks", "", version.startswith(("1.16", "1.17")))
    os.makedirs(os.path.join(game, "config"), exist_ok=True)
    open(os.path.join(game, "config", "iris.properties"), "w").write("enableShaders=true\nshaderPack=%s\n" % pack)
    return profile["mainClass"], paths


def main():
    version, out = sys.argv[1], os.path.abspath(sys.argv[2])
    # 1.12.2-optifine-bsl: with OptiFine and this shader pack
    # "rd-132211" and "inf-20100618" carry their line themselves
    looks = version.endswith("_look")
    version = version.removesuffix("_look")
    first = version.startswith(("rd-", "c0.", "inf-"))
    full, (version, *more) = version + ("_look" if looks else ""), [version] if first else version.split("-")
    pack = PACKS[more[-1]] if more else ""
    os.makedirs(out, exist_ok=True)
    info, paths = mojang["get"](version)
    # Alpha and Beta ("a1.2.6", "b1.7.3") come before every number
    number = (0,) if first or version[0] in "ab" else tuple(int(x) for x in version.split("."))
    if number < (1, 13):
        # LWJGL 2: the same classes in front of LWJGL 3 as in Crystall
        _, newer = mojang["get"]("1.20.6")
        libs = os.path.join(HERE, "..", "..", "..", "JavaApp", "libs", "lwjgl")
        paths = [old_classes()] + [os.path.join(libs, n + ".jar") for n in ("lwjgl-lwjglx", "lwjgl", "lwjgl-glfw", "lwjgl-opengl", "lwjgl-openal", "lwjgl-stb")] + [p for p in paths if not any(x in p for x in ("/lwjgl/", "jinput", "jutils", "java-objc-bridge", "/jna"))]
        paths += [p for p in newer if "/org/lwjgl/" in p and "natives" in p or "java-objc-bridge" in p or "/jna" in p]
    elif number < (1, 19):
        # Their LWJGL knows no Apple chips: the one of 1.19, as the launchers do it
        _, newer = mojang["get"]("1.19")
        paths = [p for p in paths if not any(x in p for x in ("/org/lwjgl/", "java-objc-bridge", "/jna"))]
        paths += [p for p in newer if "/org/lwjgl/" in p or "java-objc-bridge" in p or "/jna" in p]
    mojang["assets"](info)
    game = os.path.join(WORK, "run-" + full)
    # A world of a version that is newer than the game would not open
    world(os.path.join(game, "saves", "World1" if number < (1, 3) else "test"), 0 if number < (1, 9) else 169 if number < (1, 10) else 922 if number < (1, 12) else 1343 if number < (1, 13) else 1631 if number < (1, 14) else 1976 if number < (1, 15) else 2230)
    open(os.path.join(game, "options.txt"), "w").write(
        "onboardAccessibility:false\ntutorialStep:none\nmaxFps:260\nenableVsync:false\nrenderDistance:8\nsimulationDistance:6\npauseOnLostFocus:false\nguiScale:2\n"
        "skipMultiplayerWarning:true\nnarrator:0\nautoJump:false\n")
    main_class = info["mainClass"]
    if "optifine" in more:
        client = next(p for p in paths if p.endswith(os.path.join("versions", version + ".jar")))
        paths[paths.index(client)] = optifine(version, game, client, pack)
    if "iris" in more:
        main_class, more = fabric(version, game, pack)
        paths = more + [p for p in paths if "/org/ow2/asm/" not in p]  # Fabric brings its own ASM and takes no second
    new = number >= (1, 20)
    run = os.path.join(WORK, version + ".txt")
    steps = script_first(out) if first else script_ancient(version, out) if number < (1, 6) else script(new, out, (1, 16) <= number < (1, 17), 14 if number >= (1, 17) else 40) if number >= (1, 13) else script_old(number, out)
    open(run, "w").write("\n".join(steps) + "\n")
    # GLFW of the game, next to ours
    natives = os.path.join(WORK, "natives-" + version)
    os.makedirs(natives, exist_ok=True)
    import zipfile
    for p in paths:
        if "lwjgl-glfw" in p and "natives" in p:
            with zipfile.ZipFile(p) as z:
                for n in z.namelist():
                    if n.endswith("libglfw.dylib"):
                        open(os.path.join(natives, "libglfw_real.dylib"), "wb").write(z.read(n))
    glfw = os.path.join(natives, "libglfw_real.dylib")
    subprocess.run(["install_name_tool", "-id", glfw, glfw], check=True)
    subprocess.run(["codesign", "-f", "-s", "-", glfw], check=True)
    shim = os.path.join(natives, "libshim.dylib")
    subprocess.run(["clang++", "-std=c++17", "-O1", "-fobjc-arc", "-dynamiclib", "-mmacosx-version-min=13.0", os.path.join(HERE, "shim.mm"), "-o", shim,
                    "-Wl,-reexport_library," + glfw, "-L" + BUILD, "-lcrystallgl", "-framework", "AppKit", "-framework", "QuartzCore"], check=True)
    java = os.path.join(os.environ["JAVA_HOME"], "bin", "java")
    old = ["-Djava.awt.headless=true", "-Dorg.lwjgl.system.allocator=system", "-Dorg.lwjgl.util.Debug=true"] if number < (1, 13) else []
    args = [java, *old, "-Xmx3G", "-XstartOnFirstThread", "-Dorg.lwjgl.glfw.libname=" + shim, "-Dorg.lwjgl.opengl.libname=" + os.path.join(BUILD, "libcrystallgl.dylib"),
            "-cp", os.pathsep.join(paths), main_class, "--username", "Test", "--version", version, "--gameDir", game, "--assetsDir", os.path.join(WORK, "assets"),
            "--assetIndex", info["assetIndex"]["id"], "--uuid", "00000000000000000000000000000001", "--accessToken", "0", "--versionType", "release",
            "--width", "1024" if number < (1, 13) else "1280",  # the screen of the test Mac; the old window code does not notice a smaller window
             "--height", "640", "--userType", "legacy", "--userProperties", "{}"]
    if new:
        args += ["--quickPlaySingleplayer", "test"]
    if number < (1, 6):
        start, classpath = ancient(version, info, paths, game, number)
        args = [*start, *old[1:], "-Xmx1G", "-XstartOnFirstThread", "-Dorg.lwjgl.glfw.libname=" + shim, "-Dorg.lwjgl.opengl.libname=" + os.path.join(BUILD, "libcrystallgl.dylib"),
                "-cp", os.pathsep.join(classpath), "crystalltest.Start", game]
        if first:
            # As Crystall starts them: the main class and the arguments of Mojang's own file, LaunchWrapper included
            values = {"auth_player_name": "Test", "auth_session": "-", "game_directory": game, "game_assets": os.path.join(game, "resources")}
            words = [re.sub(r"\$\{(\w+)\}", lambda m: values.get(m.group(1), ""), w) for w in info.get("minecraftArguments", "").split()]
            args[args.index("crystalltest.Start"):] = [main_class, *words]
    # Message windows of the game would wait for a click for ever: their text goes to the log instead
    tools = os.path.join(WORK, "tools")
    os.makedirs(tools, exist_ok=True)
    fake = os.path.join(tools, "osascript")
    open(fake, "w").write('#!/bin/sh\necho "[Shim] MESSAGE $*" >&2\necho 1\n')
    os.chmod(fake, 0o755)
    if number < (1, 17):
        os.environ["CRYSTALL_GL_OLD"] = "1"  # as Crystall does it
        os.environ.pop("CRYSTALL_GL_LOOK", None)
        if looks:
            os.environ["CRYSTALL_GL_LOOK"] = "1"
            os.environ["CRYSTALL_GL_ATLAS"] = "2" if version.startswith(("rd-", "c0.")) else "1" if number < (1, 5) else "0"
    env = dict(os.environ, REAL_GLFW=glfw, SCRIPT=run, PATH=tools + os.pathsep + os.environ["PATH"])
    if number < (1, 6):
        env["SCREEN"] = "1024x640"  # these take the screen's size for the window's, and the test Mac's window is lower than its screen
    process = subprocess.Popen(args, cwd=game, env=env)
    try:
        code = process.wait(int(os.environ.get("LIMIT", "420")))
    except subprocess.TimeoutExpired:
        # Where does it hang?
        subprocess.run([os.path.join(os.environ["JAVA_HOME"], "bin", "jstack"), str(process.pid)], timeout=30, check=False)
        process.kill()
        code = 9
    print("the game ended with", code)
    sys.exit(1 if code else 0)


if __name__ == "__main__":
    main()
