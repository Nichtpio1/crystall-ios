#!/usr/bin/env python3
"""bench.py <variant> <results folder> <rounds>: a real Minecraft world without a screen, in turns with the options that
Crystall gives Java and with others. Measured: from the start of Java to a ready world, making new land, and ticks with animals."""
import hashlib, json, os, re, shutil, statistics, subprocess, sys, time, urllib.request

VARIANT, OUT, ROUNDS = sys.argv[1], sys.argv[2], int(sys.argv[3])
J21, J25 = os.environ["JAVA_HOME_21_ARM64"], os.environ["JAVA_HOME_25_ARM64"]
G1 = ["-XX:+UseG1GC", "-XX:G1NewSizePercent=20", "-XX:G1ReservePercent=20", "-XX:MaxGCPauseMillis=50", "-XX:G1HeapRegionSize=32M"]
CCP, FAT = "-XX:+UseCompressedClassPointers", "-XX:-UseCompressedClassPointers"
XMS = "-Xms512M"
C2 = ["-XX:MaxNodeLimit=240000", "-XX:NodeLimitFudgeFactor=8000"]
base = (J21, G1 + [FAT, XMS])
base25 = (J25, G1 + [FAT, XMS])
def young(n): return [a.replace("NewSizePercent=20", "NewSizePercent=%d" % n) for a in G1]
# name: what it is measured against, and itself
ALL = {
    "same": (base, base),
    "smallclass": (base, (J21, G1 + [CCP, XMS])),
    "noverify": (base, (J21, G1 + [FAT, XMS, "-XX:+UnlockDiagnosticVMOptions", "-XX:-BytecodeVerificationRemote"])),
    "huge": (base, (J21, G1 + [FAT, XMS, "-XX:-DontCompileHugeMethods"])),
    "nodes": (base, (J21, G1 + [FAT, XMS] + C2)),
    "plaing1": (base, (J21, ["-XX:+UseG1GC", FAT, XMS])),
    "young40": (base, (J21, young(40) + [FAT, XMS])),
    "xms": (base, (J21, G1 + [FAT, "-Xms2G"])),
    "parallel": (base, (J21, ["-XX:+UseParallelGC", FAT, XMS])),
    "java25": (base, base25),
    "small25": (base25, (J25, G1 + [CCP, XMS])),
    "compact25": (base25, (J25, G1 + [CCP, XMS, "-XX:+UseCompactObjectHeaders"])),
}
WORK = os.path.abspath("work")
JAR = os.path.join(WORK, "server.jar")


def fetch():
    os.makedirs(WORK, exist_ok=True)
    read = lambda u: urllib.request.urlopen(u, timeout=60).read()
    entry = next(v for v in json.loads(read("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"))["versions"] if v["id"] == "1.21.11")
    d = json.loads(read(entry["url"]))["downloads"]["server"]
    data = read(d["url"])
    assert hashlib.sha1(data).hexdigest() == d["sha1"]
    open(JAR, "wb").write(data)


def play(java, options):
    home = os.path.join(WORK, "run")
    for part in ("world", "logs", "gc.log"):
        p = os.path.join(home, part)
        shutil.rmtree(p) if os.path.isdir(p) else os.path.exists(p) and os.remove(p)
    os.makedirs(home, exist_ok=True)
    open(home + "/eula.txt", "w").write("eula=true\n")
    open(home + "/server.properties", "w").write(
        "level-seed=5150\nonline-mode=false\nserver-ip=127.0.0.1\nsync-chunk-writes=false\npause-when-empty-seconds=-1\nmax-tick-time=-1\nview-distance=8\n")
    t = time.time()
    p = subprocess.Popen([java + "/bin/java", "-Xmx3G", "-Xshare:off", "-XX:+UnlockExperimentalVMOptions", "-XX:-UsePerfData", "-Xlog:gc:file=gc.log"] + options + ["-jar", JAR, "nogui"],
                         cwd=home, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
    last = []

    def say(line):
        p.stdin.write(line + "\n")
        p.stdin.flush()

    def until(what, limit):
        end = time.time() + limit
        for line in p.stdout:
            last.append(line)
            del last[:-40]
            m = re.search(what, line)
            if m:
                return m
            if time.time() > end:
                break
        p.kill()
        raise SystemExit("no " + what + "\n" + "".join(last))
    try:
        until(r"Done \(", 240)
        r = {"start": time.time() - t}
        t = time.time()
        for x in range(0, 32, 16):
            for z in range(0, 32, 16):
                say("forceload add %d %d %d %d" % (2000 + x * 16, z * 16, 2000 + x * 16 + 255, z * 16 + 255))
        # Asked again and again until the last ones are there
        while True:
            say("execute if loaded 2008 0 8 if loaded 2500 0 8 if loaded 2008 0 500 if loaded 2500 0 500 if loaded 2256 0 256 run list")
            say("time query day")
            if "There are" in until(r"There are|The time is", 300).group(0):
                until("The time is", 60)
                break
            time.sleep(0.1)
        r["land"] = time.time() - t
        for n in range(240):
            say("execute positioned %d 0 %d positioned over world_surface run summon %s ~ ~1 ~" % (2100 + n % 16 * 20, 100 + n // 16 * 20, ("cow", "villager", "sheep", "pig")[n % 4]))
        say("tick sprint 400")  # warm
        until("Sprint completed", 300)
        say("tick sprint 1600")
        r["tick"] = float(until(r"or ([\d.]+) ms per tick", 300).group(1))
        say("stop")
        p.stdin.close()
        p.stdout.read()
        p.wait(60)
    finally:
        p.kill()
    pauses = [float(x) for x in re.findall(r"Pause .*? ([\d.]+)ms", open(home + "/gc.log").read())]
    r["pauses"], r["longest"] = sum(pauses) / 1000, max(pauses)
    return r


fetch()
old, new = [], []
for n in range(ROUNDS + 1):
    # Who goes first changes, and the first round only fills the disk's cache
    for which in ((old, ALL[VARIANT][0]), (new, ALL[VARIANT][1]))[:: 1 if n % 2 else -1]:
        r = play(*which[1])
        print(n, "old" if which[0] is old else "new", {k: round(v, 2) for k, v in r.items()}, flush=True)
        if n:
            which[0].append(r)
lines = []
for k in ("start", "land", "tick", "pauses", "longest"):
    a, b = [r[k] for r in old], [r[k] for r in new]
    gains = sorted((x / y - 1) * 100 for x, y in zip(a, b) if y)
    lines.append("%-10s %-8s now %8.2f  with it %8.2f  gain %+6.1f %%  (rounds %s)" % (VARIANT, k, statistics.median(a), statistics.median(b), statistics.median(gains), " ".join("%+.0f" % g for g in gains)))
print("\n".join(lines))
open(os.path.join(OUT, VARIANT + ".txt"), "w").write("\n".join(lines) + "\n")
