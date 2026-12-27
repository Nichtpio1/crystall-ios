#!/usr/bin/env python3
"""Makes a world out of real Bobby files with Natives/resources/worldmake.js and opens it in the real game.
world.py <minecraft version> <the .bobby folder> <folder for the results>. For Linux (CI)."""
import concurrent.futures, glob, gzip, json, os, shutil, struct, subprocess, sys, time, urllib.request, zipfile, zlib

version, bobby, results = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
number = tuple(int(x) for x in version.split("."))
source = os.path.dirname(os.path.abspath(__file__))
home = os.path.abspath("world-test")
libs = home + "/libraries"


# ---------- NBT, as much as a chunk needs ----------
def nbt(data):
    at = 0
    def take(n):
        nonlocal at
        at += n
        return data[at - n:at]
    def num(f):
        return struct.unpack(">" + f, take(struct.calcsize(f)))[0]
    def text():
        return take(num("H")).decode("utf-8", "replace")
    def value(t):
        if t in (1, 2, 3, 4, 5, 6):
            return num("?bhiqfd"[t] if t != 1 else "b")
        if t == 7:
            return take(num("i"))
        if t == 8:
            return text()
        if t == 9:
            kind, n = num("b"), num("i")
            return [value(kind) for _ in range(n)]
        if t == 10:
            out = {}
            while True:
                kind = num("b")
                if not kind:
                    return out
                name = text()
                out[name] = value(kind)
        if t == 11:
            return [num("i") for _ in range(num("i"))]
        if t == 12:
            return [num("Q") for _ in range(num("i"))]
        raise ValueError(t)
    kind = num("b")
    text()
    return value(kind)


def chunks(folder):
    for file in sorted(glob.glob(folder + "/r.*.mca")):
        data = open(file, "rb").read()
        if len(data) < 8192:
            continue
        for i, entry in enumerate(struct.unpack(">1024I", data[:4096])):
            if entry:
                at = (entry >> 8) * 4096
                length, how = struct.unpack(">IB", data[at:at + 5])
                body = data[at + 5:at + 4 + length]
                yield nbt(zlib.decompress(body) if how == 2 else gzip.decompress(body) if how == 1 else body)


def top(chunk):
    """The highest block that is not air at x 8, z 8 of a chunk: (x, y, z, name)"""
    level = chunk.get("Level", chunk)
    for section in sorted(level.get("sections", level.get("Sections", [])), key=lambda s: -s["Y"]):
        states = section.get("block_states")
        palette = states.get("palette") if states else section.get("Palette")
        packed = (states.get("data") if states else section.get("BlockStates")) or []
        if not palette:
            continue
        bits = max(4, (len(palette) - 1).bit_length())
        each = 64 // bits
        for y in range(15, -1, -1):
            index = y << 8 | 8 << 4 | 8
            value = (packed[index // each] >> (index % each * bits)) & ((1 << bits) - 1) if packed else 0
            name = palette[value]["Name"]
            if name not in ("minecraft:air", "minecraft:cave_air", "minecraft:void_air"):
                return level["xPos"] * 16 + 8, section["Y"] * 16 + y, level["zPos"] * 16 + 8, name


def get(url, file=None):
    if file and os.path.exists(file):
        return file
    for i in range(5):
        try:
            data = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Crystall-test"}), timeout=60).read()
            break
        except Exception:
            if i == 4:
                raise
            time.sleep(2 + i * 3)
    if not file:
        return json.loads(data)
    os.makedirs(os.path.dirname(file), exist_ok=True)
    open(file, "wb").write(data)
    return file


def maven(name):
    p = name.split(":")
    return "%s/%s/%s/%s-%s%s.jar" % (p[0].replace(".", "/"), p[1], p[2], p[1], p[2], "-" + p[3] if len(p) > 3 else "")


def fits(lib):
    rules = lib.get("rules")
    if not rules:
        return True
    good = False
    for r in rules:
        if "os" not in r or r["os"].get("name") == "linux":
            good = r["action"] == "allow"
    return good


def make(folder, regions, at):
    """As the app does it: level.dat from the script, the region files as they are"""
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder + "/region")
    for file in glob.glob(regions + "/r.*.mca"):
        subprocess.run([home + "/worldfix", file, folder + "/region/" + os.path.basename(file)], check=True)
    opt = {"name": "Crystall test", "at": {"x": at[0] + 0.5, "y": at[1] + 3, "z": at[2] + 0.5, "yaw": 45, "pitch": 30}, "dimension": "",
           "kept": {"nether": False, "end": False}, "time": int(time.time() * 1000)}
    subprocess.run(["node", "-e", "const m=require(process.argv[1]);require('fs').writeFileSync(process.argv[2],m.worldLevel(JSON.parse(process.argv[3])))",
                    os.path.abspath(source + "/../../Natives/resources/worldmake.js"), folder + "/level.dat", json.dumps(opt)], check=True)
    print("level.dat", len(gzip.decompress(open(folder + "/level.dat", "rb").read())), "bytes")


def main():
    os.makedirs(results, exist_ok=True)
    os.makedirs(home, exist_ok=True)
    subprocess.run(["gcc", "-O2", "-Wall", "-fsanitize=address,undefined", "-DWORLDFIX_MAIN", "-o", home + "/worldfix", source + "/../../Natives/worldfix.c", "-lz"], check=True)
    regions = glob.glob(bobby + "/*/*/minecraft/overworld")[0]
    spots = [s for s in (top(c) for c in chunks(regions)) if s]
    spots = spots[::max(1, len(spots) // 8)][:8]
    print("kept chunks checked:", spots)
    at = spots[len(spots) // 2]

    manifest = get("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")
    mc = get(next(v["url"] for v in manifest["versions"] if v["id"] == version))

    # ---------- the server: are the chunks there, and nothing else? ----------
    server = home + "/server"
    os.makedirs(server, exist_ok=True)
    get(mc["downloads"]["server"]["url"], server + "/server.jar")
    make(server + "/world", regions, at)
    open(server + "/eula.txt", "w").write("eula=true\n")
    open(server + "/server.properties", "w").write("online-mode=false\nlevel-name=world\nview-distance=4\ndifficulty=peaceful\nserver-port=25566\npause-when-empty-seconds=0\nmax-tick-time=-1\n")
    log = results + "/server.txt"
    out = open(log, "w")
    s = subprocess.Popen(["java", "-Xmx1500M", "-jar", "server.jar", "nogui"], cwd=server, stdin=subprocess.PIPE, stdout=out, stderr=out)

    def say(line):
        s.stdin.write((line + "\n").encode())
        s.stdin.flush()

    for _ in range(150):
        time.sleep(2)
        if "Done (" in open(log).read() or s.poll() is not None:
            break
    for x, y, z, name in spots:
        say("forceload add %d %d" % (x, z))
    say("forceload add 90008 90008")
    time.sleep(25)
    for i, (x, y, z, name) in enumerate(spots):
        say("execute if block %d %d %d %s run say FOUND-%d" % (x, y, z, name, i))
    say("execute if block 90008 64 90008 minecraft:air if block 90008 -0 90008 minecraft:air if block 90008 63 90008 minecraft:air run say VOID")
    time.sleep(8)
    say("stop")
    try:
        s.wait(90)
    except subprocess.TimeoutExpired:
        s.kill()
    text = open(log).read()
    found = sum(1 for i in range(len(spots)) if "FOUND-%d" % i in text)
    void = "] VOID" in text
    print("SERVER: %d of %d kept blocks are there, the rest of the world is %s" % (found, len(spots), "empty" if void else "NOT EMPTY"))
    good = found == len(spots) and void

    # ---------- the game: does it open the world, with the player where chosen? ----------
    if number >= (1, 20):
        jobs, path, natives = [], [], []
        for lib in mc["libraries"]:
            if not fits(lib):
                continue
            d = lib.get("downloads", {})
            if "artifact" in d:
                jobs.append((d["artifact"]["url"], libs + "/" + d["artifact"]["path"]))
                path.append(libs + "/" + d["artifact"]["path"])
        jar = home + "/client.jar"
        jobs.append((mc["downloads"]["client"]["url"], jar))
        index = get(mc["assetIndex"]["url"])
        os.makedirs(home + "/assets/indexes", exist_ok=True)
        json.dump(index, open(home + "/assets/indexes/%s.json" % mc["assetIndex"]["id"], "w"))
        for name, o in index["objects"].items():
            if "/sounds/" not in name and ("/lang/" not in name or "en_us" in name):
                jobs.append(("https://resources.download.minecraft.net/%s/%s" % (o["hash"][:2], o["hash"]), home + "/assets/objects/%s/%s" % (o["hash"][:2], o["hash"])))
        with concurrent.futures.ThreadPoolExecutor(24) as pool:
            list(pool.map(lambda j: get(*j), jobs))
        os.makedirs(home + "/natives", exist_ok=True)
        game = home + "/game"
        make(game + "/saves/world", regions, at)
        open(game + "/options.txt", "w").write("onboardAccessibility:false\ntutorialStep:none\npauseOnLostFocus:false\nrenderDistance:8\nmaxFps:30\nsoundCategory_master:0.0\n")
        screen = subprocess.Popen(["Xvfb", ":99", "-screen", "0", "854x480x24"])
        time.sleep(3)
        env = dict(os.environ, DISPLAY=":99", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe")
        log = results + "/game.txt"
        out = open(log, "w")
        play = lambda: subprocess.Popen(["java", "-Xmx2G", "-Djava.library.path=" + home + "/natives", "-cp", ":".join(path + [jar]), mc["mainClass"], "--username", "Tester",
                              "--version", version, "--gameDir", game, "--assetsDir", home + "/assets", "--assetIndex", mc["assetIndex"]["id"],
                              "--uuid", "00000000000000000000000000000001", "--accessToken", "0", "--userType", "legacy", "--versionType", "release",
                              "--quickPlaySingleplayer", "world"], cwd=game, stdout=out, stderr=out, env=env)
        c = play()
        joined = upgraded = 0
        for i in range(200):
            time.sleep(2)
            if "logged in with entity id" in open(log, errors="replace").read():
                joined += 1
            if joined > 30 or c.poll() is not None:
                break
            # From 26.1 on the game asks whether to make a backup first ("I Know What I'm Doing!"), brings the world up to
            # date and goes back to its first screen. So the world is opened a second time
            if not upgraded and 'Upgrade done for world "world"' in open(log, errors="replace").read():
                upgraded = 1
                time.sleep(5)
                c.kill()
                c.wait()
                c = play()
            if number >= (26,) and not joined and not upgraded and i % 10 == 9:
                subprocess.run(["xdotool", "mousemove", "585", "292", "click", "1"], env=env)
            if i % 20 == 19:
                subprocess.run(["import", "-window", "root", results + "/waiting-%d.png" % (i * 2)], env=env)
        subprocess.run(["import", "-window", "root", results + "/world.png"], env=env)
        c.kill()
        screen.kill()
        line = next((l for l in open(log, errors="replace") if "logged in with entity id" in l), "")
        print("GAME:", line.strip() or "did not get into the world")
        print("chosen: (%.1f, %.1f, %.1f)" % (at[0] + 0.5, at[1] + 3, at[2] + 0.5))
        good = good and "(%.1f" % (at[0] + 0.5) in line.replace(",", "")
    sys.exit(0 if good else 1)


main()
