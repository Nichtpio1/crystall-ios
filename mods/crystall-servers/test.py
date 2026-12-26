#!/usr/bin/env python3
"""Plays on a real server and counts what is kept: test.py <minecraft version> <mod jar> <folder for the results>. For Linux with xvfb (CI)."""
import concurrent.futures, glob, json, os, platform, shutil, struct, subprocess, sys, time, urllib.request, zipfile

version, mod, results = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
number = tuple(int(x) for x in version.split("."))
home = os.path.abspath("server-test")
game, server, libs = home + "/game", home + "/server", home + "/libraries"


def get(url, file=None):
    if file and os.path.exists(file):
        return file
    for i in range(5):
        try:
            data = urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Crystall-test"}), timeout=60).read()
            break
        except Exception as e:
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


def main():
    for d in (game + "/mods", server, results):
        os.makedirs(d, exist_ok=True)
    manifest = get("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")
    mc = get(next(v["url"] for v in manifest["versions"] if v["id"] == version))
    loader = next(v["loader"]["version"] for v in get("https://meta.fabricmc.net/v2/versions/loader/" + version) if v["loader"]["stable"])
    fabric = get("https://meta.fabricmc.net/v2/versions/loader/%s/%s/profile/json" % (version, loader))
    jobs, path, natives, have = [], [], [], set()
    for lib in fabric["libraries"]:
        file = maven(lib["name"])
        jobs.append((lib.get("url", "https://maven.fabricmc.net/") + file, libs + "/" + file))
        path.append(libs + "/" + file)
        have.add(":".join(lib["name"].split(":")[:2]))
    for lib in mc["libraries"]:
        if not fits(lib) or (":".join(lib["name"].split(":")[:2]) in have and "natives" not in lib["name"]):
            continue
        d = lib.get("downloads", {})
        if "artifact" in d:
            jobs.append((d["artifact"]["url"], libs + "/" + d["artifact"]["path"]))
            path.append(libs + "/" + d["artifact"]["path"])
        kind = lib.get("natives", {}).get("linux")
        if kind:
            n = d["classifiers"][kind]
            jobs.append((n["url"], libs + "/" + n["path"]))
            natives.append(libs + "/" + n["path"])
    jar = home + "/client.jar"
    jobs += [(mc["downloads"]["client"]["url"], jar), (mc["downloads"]["server"]["url"], server + "/server.jar")]
    index = get(mc["assetIndex"]["url"])
    os.makedirs(home + "/assets/indexes", exist_ok=True)
    json.dump(index, open(home + "/assets/indexes/%s.json" % mc["assetIndex"]["id"], "w"))
    for name, o in index["objects"].items():
        if "/sounds/" not in name and ("/lang/" not in name or "en_us" in name):
            jobs.append(("https://resources.download.minecraft.net/%s/%s" % (o["hash"][:2], o["hash"]), home + "/assets/objects/%s/%s" % (o["hash"][:2], o["hash"])))
    for slug in ("bobby", "fabric-api"):
        found = get('https://api.modrinth.com/v2/project/%s/version?game_versions=%%5B%%22%s%%22%%5D&loaders=%%5B%%22fabric%%22%%5D' % (slug, version))[0]
        f = next((x for x in found["files"] if x["primary"]), found["files"][0])
        print(slug, found["version_number"])
        jobs.append((f["url"], game + "/mods/" + f["filename"]))
    with concurrent.futures.ThreadPoolExecutor(24) as pool:
        list(pool.map(lambda j: get(*j), jobs))
    os.makedirs(home + "/natives", exist_ok=True)
    for n in natives:
        zipfile.ZipFile(n).extractall(home + "/natives")

    open(server + "/eula.txt", "w").write("eula=true\n")
    open(server + "/server.properties", "w").write("online-mode=false\nlevel-seed=crystall\nview-distance=6\nsimulation-distance=4\nspawn-protection=0\ndifficulty=peaceful\ngamemode=creative\nenforce-secure-profile=false\nserver-port=25565\npause-when-empty-seconds=0\n")
    slog = open(results + "/server.txt", "w")
    s = subprocess.Popen(["java", "-Xmx1500M", "-jar", "server.jar", "nogui"], cwd=server, stdin=subprocess.PIPE, stdout=slog, stderr=slog)
    for _ in range(150):
        time.sleep(2)
        if "Done (" in open(results + "/server.txt").read():
            break
    open(game + "/options.txt", "w").write("onboardAccessibility:false\nskipMultiplayerWarning:true\ntutorialStep:none\npauseOnLostFocus:false\nrenderDistance:6\nmaxFps:30\nsoundCategory_master:0.0\njoinedFirstServer:true\n")
    # Joins as Crystall does: older versions wait for their loading, asked with a number to see that this works too
    env = dict(os.environ, LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe")
    if number < (1, 20):
        subprocess.run(["gcc", "-shared", "-fPIC", "-o", home + "/wait.so", os.path.join(os.path.dirname(os.path.abspath(__file__)), "wait.c"), "-ldl", "-lpthread"], check=True)
        env.update(LD_PRELOAD=home + "/wait.so", CRYSTALL_JOIN_WAIT="1", CRYSTALL_QUICKPLAY_SERVER="127.0.0.1:25565")
    # 1.16.4 and 1.16.5 ask Microsoft whether an account may play online, and a made-up one may not. Without an answer they go ahead
    nowhere = ["-Dminecraft.api.%s.host=https://nowhere.invalid" % n for n in ("auth", "account", "session", "services")] if version in ("1.16.4", "1.16.5") else []
    asked = ["--quickPlayMultiplayer", "localhost:25565"] if number >= (1, 20) else ["--server", "join.crystall", "--port", "25565"]
    clog = open(results + "/game.txt", "w")
    c = subprocess.Popen(["xvfb-run", "-a", "-s", "-screen 0 854x480x24", "java", "-Xmx2G", "-Djava.library.path=" + home + "/natives", "-Dfabric.addMods=" + mod] + nowhere + [
                          "-cp", ":".join(path + [jar]), fabric["mainClass"], "--username", "Tester", "--version", version, "--gameDir", game, "--assetsDir", home + "/assets",
                          "--assetIndex", mc["assetIndex"]["id"], "--uuid", "00000000000000000000000000000001", "--accessToken", "0", "--userType", "legacy", "--versionType", "release"] + asked,
                         cwd=game, stdout=clog, stderr=clog, env=env)
    joined = 0
    for _ in range(150):
        time.sleep(2)
        if "joined the game" in open(results + "/server.txt").read():
            joined += 1
        # Stands still for a minute: without the mod nothing would be kept
        if joined > 40 or c.poll() is not None:
            break
    s.stdin.write(b"stop\n")
    s.stdin.flush()
    time.sleep(20)
    subprocess.run(["pkill", "-f", "net.fabricmc.loader"])
    time.sleep(3)
    s.kill()
    chunks = 0
    for file in glob.glob(game + "/.bobby/**/r.*.mca", recursive=True):
        head = open(file, "rb").read(4096)
        n = sum(1 for x in struct.unpack(">1024I", head) if x) if len(head) == 4096 else 0
        print(os.path.relpath(file, game), n, "chunks")
        chunks += n
    if os.path.isdir(game + "/.bobby"):
        shutil.copytree(game + "/.bobby", results + "/bobby", dirs_exist_ok=True)
    print("KEPT", chunks, "chunks on", version)
    for line in open(results + "/game.txt", errors="replace"):
        if "Crystall Servers" in line:
            print(line.rstrip())
    # 13 x 13 around the player with a view distance of 6
    sys.exit(0 if chunks >= 120 else 1)


main()
