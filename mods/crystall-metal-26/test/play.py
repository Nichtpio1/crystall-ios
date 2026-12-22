#!/usr/bin/env python3
"""Only for the test build: starts plain Minecraft (from Mojang's servers, no mod loader) with the agent.

play.py <version> <results folder> <agent.jar or off> <libcrystallmetal.dylib>
play.py get <version> <folder>: only fetches the client and its libraries
"""
import concurrent.futures, glob, hashlib, json, os, platform, subprocess, sys, urllib.request, zipfile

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


def assets(info):
    index = json.load(open(fetch(info["assetIndex"]["url"], os.path.join(WORK, "assets", "indexes", info["assetIndex"]["id"] + ".json"))))
    wanted = {o["hash"] for n, o in index["objects"].items() if "/sounds/" not in n and not (n.startswith("minecraft/lang/"))}
    with concurrent.futures.ThreadPoolExecutor(24) as pool:
        list(pool.map(lambda h: fetch("https://resources.download.minecraft.net/%s/%s" % (h[:2], h), os.path.join(WORK, "assets", "objects", h[:2], h), h), wanted))


def main():
    if sys.argv[1] == "get":
        print(get(sys.argv[2])[1][0])
        return
    version, out, agent, engine = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3], sys.argv[4]
    os.makedirs(out, exist_ok=True)
    info, paths = get(version)
    assets(info)
    java = os.path.join(os.environ["JAVA_HOME"], "bin")
    cls = os.path.join(WORK, "driver-" + version)
    os.makedirs(cls, exist_ok=True)
    subprocess.run([os.path.join(java, "javac"), "-nowarn", "-proc:none", "-d", cls, "-cp", os.pathsep.join(paths), os.path.join(HERE, "Driver.java")], check=True)
    driver = os.path.join(WORK, "driver-%s.jar" % version)
    with zipfile.ZipFile(driver, "w") as z:
        z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nPremain-Class: Driver\n\n")
        for f in glob.glob(cls + "/*.class"):
            z.write(f, os.path.basename(f))
    game = os.path.join(WORK, "run-" + version)
    os.makedirs(game, exist_ok=True)
    packs = os.environ.get("PACKS")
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
    args = [os.path.join(java, "java"), "-Xmx3G", "--enable-native-access=ALL-UNNAMED", "-Ddriver.out=" + out]
    if MAC:
        args.append("-XstartOnFirstThread")
    if agent != "off":
        args += ["-javaagent:" + os.path.abspath(agent), "-Dcrystall.metal.lib=" + os.path.abspath(engine), "-Dcrystall.metal.check=true"]
        # Minecraft and the engine use one shaderc in Crystall. Two different ones in a process mix up their C++ and crash
        if MAC:
            args.append("-Dorg.lwjgl.shaderc.libname=" + os.path.expanduser("~/metal-tools/lib/libshaderc_shared.dylib"))
        else:
            args.append("-Dcrystall.metal.dry=true")
    args += ["-javaagent:" + driver, "-cp", os.pathsep.join(paths), info["mainClass"], "--username", "Test", "--version", version, "--gameDir", game,
             "--assetsDir", os.path.join(WORK, "assets"), "--assetIndex", info["assetIndex"]["id"], "--uuid", "00000000000000000000000000000001",
             "--accessToken", "0", "--versionType", "release", "--width", "1280", "--height", "720"]
    if os.environ.get("DEBUGGER"):
        # Java uses these signals itself. The debugger stops only where the game is ended
        q = ["lldb", "--batch", "-o", "settings set target.env-vars MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog",
             "-o", "process launch --stop-at-entry", "-o", "process handle -n false -p true -s false SIGSEGV SIGBUS SIGILL SIGFPE SIGUSR1 SIGUSR2 SIGPIPE",
             "-o", "process continue", "-o", "thread info", "-o", "bt 60", "-o", "image list -o -f -h", "-o", "process kill", "--"]
        subprocess.run(q + args, cwd=game, timeout=420)
        return
    try:
        code = subprocess.run(args, cwd=game, timeout=1100 if packs else 600).returncode
    except subprocess.TimeoutExpired:
        code = 9
    print("the game ended with", code)
    sys.exit(1 if code else 0)


main()
