#!/usr/bin/env python3
"""Builds crystall-metal-agent.jar: the Metal backend for Minecraft 26.1 and later, with the agent that adds it.

build.py <out.jar> <java home> <libraries folder> [--fabric <engine or -> <folder>] <version>=<client.jar>...
--fabric: also a mod for each version, for Macs, with the engine in it (fabric/)

The sources are written once. "import mc.X" finds the class X in the Minecraft jar at hand (Mojang moves them between
versions), and //#if 26.3 ... //#else ... //#end separates what really differs (26.3: that version or later, 26.2: it and 26.1, 26.1: only it,
packs: the versions with shader packs).
The code for shader packs is the one of crystall-metal: names.py translates it, packs/*.parts replaces what is different.
26.1 is made from crystall-metal alone, see older.py.
"""
import glob, json, os, re, shutil, struct, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import names, older

# Where shader packs work. 26.4 draws the world and the sky in a new way
PACKS = ["26.1", "26.2", "26.3"]
SHARED = os.path.join(HERE, "..", "crystall-metal", "src", "main", "java", "net", "crystall", "metal")


def read(p):
    return open(p, encoding="utf-8").read()


def choose(text, version):
    out, on = [], [True]
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("//#if"):
            what = s.split()[1]
            on.append(version in PACKS if what == "packs" else version == what if what == "26.1" else version <= "26.2" if what == "26.2" else version >= what)
        elif s == "//#else":
            on[-1] = not on[-1]
        elif s == "//#end":
            on.pop()
        elif all(on):
            out.append(line)
    return "\n".join(out) + "\n"


def resolve(text, classes):
    def find(m):
        base, name = m.group(1), m.group(2)
        if base:
            return "import %s;" % classes["BaseGpu" + name[3:]] if "BaseGpu" + name[3:] in classes else ""
        return "import %s;" % classes[name] if name in classes else ""
    text = re.sub(r"^import mc\.(base\.)?(\w+);$", find, text, flags=re.M)
    # Without a base class the type itself is the one to extend
    def base(m):
        name = m.group(1)
        return "Base" + name if "Base" + name in classes else name if name in ("",) else name
    for name in set(re.findall(r"BaseOf_(\w+)", text)):
        if "Base" + name not in classes and not re.search(r"^import .*\.%s;$" % name, text, flags=re.M):
            text = text.replace("\n\n", "\n\nimport %s;\n" % classes[name], 1)
    text = re.sub(r"BaseOf_(\w+)", base, text)
    return text


def readable(jar, folder):
    """An older javac may read the jar of a newer Java when the version in its classes says so."""
    target = os.path.join(folder, "mc.jar")
    with zipfile.ZipFile(jar) as z, zipfile.ZipFile(target, "w") as o:
        for n in z.namelist():
            if n.endswith(".class"):
                b = bytearray(z.read(n))
                if b[7] > 65:
                    b[4:8] = b"\0\0\0\x41"
                o.writestr(n, bytes(b))
    return target


def known(jar):
    """What a backend has to do in this version: the method types of the classes it implements (see MetalAgent.unknown)"""
    lines = []
    with zipfile.ZipFile(jar) as z:
        for n in sorted(z.namelist()):
            if re.search(r"/(GpuBackend|GpuDeviceBackend|CommandEncoderBackend|RenderPassBackend|GpuSurfaceBackend|TransientMemory|GpuFence|GpuQueryPool|FrontendGpuDevice)\.class$", n):
                b, i, types = z.read(n), 10, []
                left = struct.unpack(">H", b[8:10])[0] - 1
                while left > 0:
                    tag, left = b[i], left - 1
                    if tag == 1:
                        size = struct.unpack(">H", b[i + 1:i + 3])[0]
                        t = b[i + 3:i + 3 + size].decode("utf-8", "replace")
                        if t.startswith("(") and ")" in t and "<" not in t and " " not in t:
                            types.append(t)
                        i += 3 + size
                    elif tag in (5, 6):
                        i, left = i + 9, left - 1
                    else:
                        i += 4 if tag == 15 else 3 if tag in (7, 8, 16, 19, 20) else 5
                lines.append(" ".join([n[:-6]] + types))
    return "\n".join(lines).encode()


def parents(b):
    """The names of the class it extends and of its interfaces"""
    i, left, text, classes, k = 10, struct.unpack(">H", b[8:10])[0], {}, {}, 1
    while k < left:
        tag = b[i]
        if tag == 1:
            size = struct.unpack(">H", b[i + 1:i + 3])[0]
            text[k] = b[i + 3:i + 3 + size]
            i += 3 + size
        else:
            if tag == 7:
                classes[k] = struct.unpack(">H", b[i + 1:i + 3])[0]
            i += {3: 5, 4: 5, 5: 9, 6: 9, 15: 4, 7: 3, 8: 3, 16: 3, 19: 3, 20: 3}.get(tag, 5)
            k += tag in (5, 6)
        k += 1
    n = struct.unpack(">H", b[i + 6:i + 8])[0]
    return [text[classes[c]].decode().replace("/", ".") for c in struct.unpack(">%dH" % (n + 1), b[i + 4:i + 6] + b[i + 8:i + 8 + n * 2]) if c]


# The faster world (net.crystall.metal.fast) is only for 1.21.11
WITH_SIDES = """                    Faces faces = (Object) b instanceof Faces.Holder h && Fast.world() && Fast.faces ? h.crystall$faces() : null;
                    if (faces == null) {
                        pass.drawIndexed(0, 0, b.getIndexCount(), 1);
                    } else {
                        faces.draw(lit, (start, count) -> pass.drawIndexed(0, start * 6, count * 6, 1));
                    }
"""
SLOW = [("import net.crystall.metal.fast.Faces;\nimport net.crystall.metal.fast.Fast;\n", ""), ("        int lit = Faces.lit(this.frame.toLight());\n", ""),
    (WITH_SIDES, "                    pass.drawIndexed(0, 0, b.getIndexCount(), 1);\n")]


def packs(version, classes):
    """The sources of the shader pack code for this version: {file: text}"""
    out = {}
    for f in ["ShaderRenderer.java", "Shaders.java"] + ["shaders/" + os.path.basename(p) for p in glob.glob(os.path.join(SHARED, "shaders", "*.java"))] + ["gui/PackScreen.java", "gui/ShadersScreen.java"]:
        name = os.path.basename(f)[:-5]
        parts = os.path.join(HERE, "packs", name + ".parts")
        text = read(os.path.join(SHARED, f)).replace("\r\n", "\n")
        if name == "ShaderRenderer":
            for old, new in SLOW:
                assert text.count(old) == 1, old
                text = text.replace(old, new)
        out[f] = names.translate(name, text, choose(read(parts), version) if os.path.exists(parts) else "", classes)
        out[f] = re.sub(r"\bmc\.(PrimitiveTopology|IndexType)\b", lambda m: classes[m.group(1)], out[f])
        if version <= "26.2":
            out[f] = out[f].replace("com.mojang.blaze3d.Blaze3D.openPath(", "Util.getPlatform().openPath(")
        if version == "26.1":
            out[f] = older.rename(out[f])
    return out


def fabric(work, javac, java, cp, version, jar, made, agent, engine, folder):
    """The same as a mod: the classes of the backend as they are, and the agent's changes made by a mixin plugin"""
    w = os.path.join(work, "fabric-" + version)
    os.makedirs(w)
    there = set(zipfile.ZipFile(jar).namelist())
    targets = subprocess.run([os.path.join(java, "bin", "java"), "-cp", agent, "net.crystall.metal.agent.MetalAgent", version], check=True, capture_output=True, text=True).stdout.split()
    targets += [n[:-6] for n in there if n.endswith("/vulkan/VulkanBackend.class")]
    lost = [t for t in targets if t + ".class" not in there]
    assert not lost, lost
    source = os.path.join(w, "Places.java")
    open(source, "w", encoding="utf-8").write("package net.crystall.metal.mixin;\n\n@org.spongepowered.asm.mixin.Mixin(targets = {%s})\nabstract class Places {\n}\n"
                                              % ", ".join('"%s"' % t.replace("/", ".") for t in targets))
    for release, sources in (("21", [source]), ("25", glob.glob(os.path.join(HERE, "fabric", "*.java")))):
        subprocess.run([javac, "--release", release, "-encoding", "UTF-8", "-nowarn", "-proc:none", "-d", w, "-cp", os.pathsep.join([agent] + cp)] + sources, check=True)
    files = {name.replace(".", "/") + ".class": data for name, data in made.items()}
    for base in (w, agent):
        for p in glob.glob(base + "/net/**/*.class", recursive=True):
            files[os.path.relpath(p, base).replace(os.sep, "/")] = open(p, "rb").read()
    files["crystall/%s/known.txt" % version] = known(jar)
    number = re.search(r'^version = "([^"]+)"', read(os.path.join(HERE, "..", "crystall-metal", "build.gradle.kts")), flags=re.M).group(1)
    mod = json.loads(read(os.path.join(HERE, "fabric", "fabric.mod.json")))
    mod["version"], mod["depends"]["minecraft"] = number, "~" + version
    files["fabric.mod.json"] = json.dumps(mod, indent=2).encode()
    files["crystall-metal.mixins.json"] = read(os.path.join(HERE, "fabric", "crystall-metal.mixins.json")).encode()
    files["assets/crystall-metal/icon.png"] = open(os.path.join(SHARED, *[".."] * 4, "resources", "assets", "crystall-metal", "icon.png"), "rb").read()
    if engine != "-":
        files["crystall/libcrystallmetal.dylib"] = open(engine, "rb").read()
    os.makedirs(folder, exist_ok=True)
    out = os.path.join(folder, "Crystall-Metal-Mac-%s.jar" % version)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(files):
            z.writestr(name, files[name])
    print("made", out, os.path.getsize(out))


def main():
    rest, mods = sys.argv[4:], None
    if rest[0] == "--fabric":
        mods, rest = rest[1:3], rest[3:]
    out, java, libs, jars = sys.argv[1], sys.argv[2], sys.argv[3], dict(a.split("=", 1) for a in rest)
    javac = os.path.join(java, "bin", "javac")
    work = tempfile.mkdtemp()
    want = re.compile(r"(joml|jspecify|fastutil|slf4j-api|logging-\d|lwjgl|tracy|datafixer|guava|authlib|brigadier|sponge-mixin|asm-)")
    libraries = [p for p in glob.glob(os.path.join(libs, "**", "*.jar"), recursive=True) if want.search(os.path.basename(p)) and "natives" not in p]
    entries, all = [], {}
    try:
        for version, jar in jars.items():
            w = os.path.join(work, version)
            src, cls = os.path.join(w, "src"), os.path.join(w, "cls")
            os.makedirs(src), os.makedirs(cls)
            classes = {}
            for n in zipfile.ZipFile(jar).namelist():
                if n.startswith("com/mojang/") and n.endswith(".class"):
                    path = n[:-6].replace("/", ".")
                    simple = path.rsplit(".", 1)[1]
                    if "$" in simple:
                        if simple.split("$")[-1].isdigit():
                            continue
                        path, simple = path.replace("$", "."), simple.split("$")[-1]
                    # The interfaces for all backends win over those of one
                    if simple not in classes or "vulkan" in classes[simple] or "opengl" in classes[simple]:
                        classes[simple] = path
            if version == "26.1":
                classes["PrimitiveTopology"] = classes["VertexFormat"] + ".Mode"
            files = glob.glob(os.path.join(HERE, "src", "net", "crystall", "metal", "*.java"))
            files += [os.path.join(SHARED, "CM.java"), os.path.join(SHARED, "Recorder.java")]
            if version == "26.1":
                files = files[-2:] + [f for f in files if os.path.basename(f) in ("ShaderRenderer.java", "Hooks.java")]
                for f, text in older.make(lambda n: read(os.path.join(SHARED, n + ".java")), classes).items():
                    open(os.path.join(src, f), "w", encoding="utf-8").write(text)
            for f in files:
                text = resolve(choose(read(f), version), classes)
                if version == "26.1":
                    text = older.rename(text)
                text = text.replace("net.minecraft.client.util.TextureAllocationException", "IllegalStateException")
                # Only the Fabric mod has to look for other mods that draw
                text = text.replace("!MetalPlugin.alone()", "false")
                if "WINDOW_ERROR" in text:
                    text = text.replace("WINDOW_ERROR", "com.mojang.blaze3d.GLFWErrorCapture.Error")
                if text.strip():
                    open(os.path.join(src, os.path.basename(f)), "w", encoding="utf-8").write(text)
            if version in PACKS:
                for f, text in packs(version, classes).items():
                    os.makedirs(os.path.dirname(os.path.join(src, f)), exist_ok=True)
                    open(os.path.join(src, f), "w", encoding="utf-8").write(text)
            cp = [readable(jar, w)]
            own = "3.4" if version == "26.3" else "3.3"
            cp += sorted(libraries, reverse=True)
            args = os.path.join(w, "args")
            open(args, "w", encoding="utf-8").write("\n".join('"%s"' % a.replace("\\", "/") for a in [
                "--release", "21", "-encoding", "UTF-8", "-nowarn", "-proc:none", "-d", cls, "-cp", os.pathsep.join(cp)] + glob.glob(src + "/**/*.java", recursive=True)))
            r = subprocess.run([javac, "-J-Duser.language=en", "@" + args], capture_output=True, text=True)
            print(version, "javac", r.returncode, r.stderr[:12000].replace(src, ""))
            if r.returncode:
                sys.exit(1)
            made = {os.path.relpath(p, cls).replace(os.sep, "/")[:-6].replace("/", "."): open(p, "rb").read()
                    for p in sorted(glob.glob(cls + "/net/crystall/metal/**/*.class", recursive=True))}
            all[version] = made
            # A class can only be added when the ones it is made from are there
            order = []

            def add(name):
                if name in made and name not in order:
                    for q in parents(made[name]):
                        add(q)
                    order.append(name)
            for name in made:
                add(name)
                entries.append(("crystall/%s/%s.bin" % (version, name), made[name]))
            entries.append(("crystall/%s/known.txt" % version, known(jar)))
            entries.append(("crystall/%s/classes.txt" % version, "\n".join(order).encode()))
        cls = os.path.join(work, "agent")
        subprocess.run([javac, "--release", "25", "-encoding", "UTF-8", "-d", cls] + glob.glob(os.path.join(HERE, "agent/net/crystall/metal/agent/*.java")), check=True)
        for version in all if mods else ():
            fabric(work, javac, java, libraries, version, jars[version], all[version], cls, *mods)
        for p in glob.glob(cls + "/net/crystall/metal/agent/*.class"):
            entries.append(("net/crystall/metal/agent/" + os.path.basename(p), open(p, "rb").read()))
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nPremain-Class: net.crystall.metal.agent.MetalAgent\nCan-Redefine-Classes: true\n\n")
            for name, data in entries:
                z.writestr(name, data)
        print("made", out, os.path.getsize(out))
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
