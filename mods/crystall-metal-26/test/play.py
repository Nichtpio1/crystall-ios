#!/usr/bin/env python3
"""Only for the test build: starts plain Minecraft (from Mojang's servers, no mod loader) with the agent.

play.py <version> <results folder> <agent.jar or off> <libcrystallmetal.dylib>
play.py get <version>: only fetches the client and its libraries
With FABRIC=1 it is the mod for Macs, with Fabric and Fabric API; "off" as engine takes the one in the mod
"""
import concurrent.futures, glob, hashlib, json, os, platform, shutil, subprocess, sys, urllib.request, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
WORK = os.path.join(HERE, "..", "build", "play")
MAC = platform.system() == "Darwin"
NAME, ARCH = ("osx", "arm64" if platform.machine() == "arm64" else "x86_64") if MAC else ("linux", "x86_64")


def fetch(url, path, sha=None):
    if os.path.exists(path):
        return path
    os.makedirs(os.path.dirname(path), exist_ok=True)
    for attempt in range(4):
        try:
            data = urllib.request.urlopen(url, timeout=60).read()
            if sha and hashlib.sha1(data).hexdigest() != sha:
                raise IOError("wrong checksum")
            open(path + ".part", "wb").write(data)
            os.replace(path + ".part", path)
            return path
        except Exception as e:
            error = e
    raise error


def allowed(rules):
    ok = not rules
    for r in rules or []:
        o = r.get("os", {})
        if "features" in r or o.get("name", NAME) != NAME or o.get("arch", ARCH) != ARCH:
            continue
        ok = r["action"] == "allow"
    return ok


def get(version):
    manifest = json.loads(urllib.request.urlopen("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json", timeout=60).read())
    entry = next(v for v in manifest["versions"] if v["id"] == version)
    info = json.load(open(fetch(entry["url"], os.path.join(WORK, "versions", version + ".json"))))
    jobs = [(info["downloads"]["client"], os.path.join(WORK, "versions", version + ".jar"))]
    for lib in info["libraries"]:
        if allowed(lib.get("rules")) and "artifact" in lib.get("downloads", {}):
            a = lib["downloads"]["artifact"]
            n = lib["name"]
            if "natives-" in n and not (n.endswith("natives-macos-arm64" if ARCH == "arm64" else "natives-macos") if MAC else n.endswith("natives-linux")):
                continue
            jobs.append((a, os.path.join(WORK, "libraries", a["path"])))
    with concurrent.futures.ThreadPoolExecutor(16) as pool:
        paths = list(pool.map(lambda j: fetch(j[0]["url"], j[1], j[0]["sha1"]), jobs))
    return info, paths


def fabric(version):
    """The class that starts Fabric, and its libraries"""
    def ask(url):
        return json.loads(urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "crystall-test"}), timeout=60).read())
    base = "https://meta.fabricmc.net/v2/versions/loader/" + version
    profile = ask("%s/%s/profile/json" % (base, ask(base)[0]["loader"]["version"]))
    paths = []
    for lib in profile["libraries"]:
        group, name, v = lib["name"].split(":")
        path = "%s/%s/%s/%s-%s.jar" % (group.replace(".", "/"), name, v, name, v)
        paths.append(fetch(lib["url"].rstrip("/") + "/" + path.replace("+", "%2B"), os.path.join(WORK, "libraries", path), lib.get("sha1")))
    return profile["mainClass"], paths


def assets(info):
    index = json.load(open(fetch(info["assetIndex"]["url"], os.path.join(WORK, "assets", "indexes", info["assetIndex"]["id"] + ".json"))))
    wanted = {o["hash"] for n, o in index["objects"].items() if "/sounds/" not in n and not (n.startswith("minecraft/lang/"))}
    with concurrent.futures.ThreadPoolExecutor(24) as pool:
        list(pool.map(lambda h: fetch("https://resources.download.minecraft.net/%s/%s" % (h[:2], h), os.path.join(WORK, "assets", "objects", h[:2], h), h), wanted))


def main():
    if sys.argv[1] == "get":
        print(get(sys.argv[2])[1][0])
        if os.environ.get("FABRIC"):
            print(fabric(sys.argv[2])[0])
        return
    version, out, agent, engine = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3], sys.argv[4]
    os.makedirs(out, exist_ok=True)
    info, paths = get(version)
    assets(info)
    java = os.path.join(os.environ["JAVA_HOME"], "bin")
    cls = os.path.join(WORK, "driver-" + version)
    os.makedirs(cls, exist_ok=True)
    source = open(os.path.join(HERE, "Driver.java"), encoding="utf-8").read()
    if version.startswith("26.1"):
        for a, b in (("mc.gui.setScreen(", "mc.setScreen("), ("mc.gui.screen()", "mc.screen"), ("mc.gui.overlay()", "mc.getOverlay()"),
                     ("Screenshot.grab(mc, false)", "Screenshot.grab(mc.gameDirectory, mc.getMainRenderTarget(), m -> {})")):
            source = source.replace(a, b)
    os.makedirs(cls + "-source", exist_ok=True)
    open(os.path.join(cls + "-source", "Driver.java"), "w", encoding="utf-8").write(source)
    subprocess.run([os.path.join(java, "javac"), "-nowarn", "-proc:none", "-d", cls, "-cp", os.pathsep.join(paths), os.path.join(cls + "-source", "Driver.java")], check=True)
    driver = os.path.join(WORK, "driver-%s.jar" % version)
    mod = os.environ.get("FABRIC") and agent != "off"
    with zipfile.ZipFile(driver, "w") as z:
        z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nPremain-Class: Driver\n\n")
        if mod:
            z.writestr("fabric.mod.json", json.dumps({"schemaVersion": 1, "id": "crystall-driver", "version": "1", "entrypoints": {"client": ["Driver::fabric"]}}))
        for f in glob.glob(cls + "/*.class"):
            z.write(f, os.path.basename(f))
    game = os.path.join(WORK, "run-" + version)
    os.makedirs(game, exist_ok=True)
    packs = os.environ.get("PACKS")
    if mod:
        main, more = fabric(version)
        os.makedirs(os.path.join(game, "mods"), exist_ok=True)
        for f in (agent, driver):
            shutil.copy(f, os.path.join(game, "mods"))
        # Most players have it, and it changes how Minecraft draws
        q = urllib.request.Request('https://api.modrinth.com/v2/project/fabric-api/version?loaders=["fabric"]&game_versions=["%s"]'.replace('"', "%%22") % version, headers={"User-Agent": "crystall-test"})
        for f in [f for v in json.load(urllib.request.urlopen(q, timeout=60))[:1] for f in v["files"] if f["primary"]]:
            print("with", f["filename"])
            shutil.copy(fetch(f["url"].replace("+", "%2B"), os.path.join(WORK, "libraries", f["filename"]), f["hashes"]["sha1"]), os.path.join(game, "mods"))
    if packs:
        # Straight from where their authors publish them, not kept
        os.makedirs(os.path.join(game, "shaderpacks"), exist_ok=True)
        for slug in packs.split():
            q = urllib.request.Request("https://api.modrinth.com/v2/project/%s/version" % slug, headers={"User-Agent": "crystall-test"})
            all = json.load(urllib.request.urlopen(q, timeout=60))
            url = next(f["url"] for v in all if v["version_type"] == "release" for f in v["files"] if f["primary"])
            q = urllib.request.Request(url, headers={"User-Agent": "crystall-test"})
            open(os.path.join(game, "shaderpacks", slug + ".zip"), "wb").write(urllib.request.urlopen(q, timeout=120).read())
            print(slug, url)
    open(os.path.join(game, "options.txt"), "w").write(
        "onboardAccessibility:false\ntutorialStep:none\nmaxFps:260\nenableVsync:false\nrenderDistance:8\npauseOnLostFocus:false\nguiScale:2\nskipMultiplayerWarning:true\nnarrator:0\n")
    args = [os.path.join(java, "java"), "-Xmx3G", "--enable-native-access=ALL-UNNAMED", "-Ddriver.out=" + out, "-Ddriver.hurry=" + ("true" if os.environ.get("HURRY") else "false")]
    if MAC:
        args.append("-XstartOnFirstThread")
    if mod:
        args += ["-Dcrystall.metal.check=true"] + ([] if engine == "off" else ["-Dcrystall.metal.lib=" + os.path.abspath(engine), "-Dcrystall.metal.dry=true"])
        # Each library once, as launchers do it: those of Fabric first
        paths = more + [p for p in paths if os.path.basename(os.path.dirname(os.path.dirname(p))) not in {os.path.basename(os.path.dirname(os.path.dirname(m))) for m in more}]
        info["mainClass"] = main
    elif agent != "off":
        args += ["-javaagent:" + os.path.abspath(agent), "-Dcrystall.metal.lib=" + os.path.abspath(engine), "-Dcrystall.metal.check=true"]
        # Minecraft and the engine use one shaderc in Crystall. Two different ones in a process mix up their C++ and crash
        if MAC:
            args.append("-Dorg.lwjgl.shaderc.libname=" + os.path.expanduser("~/metal-tools/lib/libshaderc_shared.dylib"))
        else:
            args.append("-Dcrystall.metal.dry=true")
    args += ([] if mod else ["-javaagent:" + driver]) + ["-cp", os.pathsep.join(paths), info["mainClass"], "--username", "Test", "--version", version, "--gameDir", game,
             "--assetsDir", os.path.join(WORK, "assets"), "--assetIndex", info["assetIndex"]["id"], "--uuid", "00000000000000000000000000000001",
             "--accessToken", "0", "--versionType", "release", "--width", "1280", "--height", "720"]
    try:
        code = subprocess.run(args, cwd=game, timeout=1100 if packs else 600).returncode
    except subprocess.TimeoutExpired:
        code = 9
    print("the game ended with", code)
    sys.exit(1 if code else 0)


main()
