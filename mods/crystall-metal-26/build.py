#!/usr/bin/env python3
"""Builds crystall-metal-agent.jar: the Metal backend for Minecraft 26.2 and later, with the agent that adds it.

build.py <out.jar> <java home> <libraries folder> <version>=<client.jar>...

The sources are written once. "import mc.X" finds the class X in the Minecraft jar at hand (Mojang moves them between
versions), and //#if 26.3 ... //#else ... //#end separates what really differs (26.3: that version or later, 26.2: only it).
"""
import glob, os, re, shutil, struct, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.join(HERE, "..", "crystall-metal", "src", "main", "java", "net", "crystall", "metal")


def read(p):
    return open(p, encoding="utf-8").read()


def choose(text, version):
    out, on = [], [True]
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("//#if"):
            on.append(version == "26.2" if s.split()[1] == "26.2" else version >= s.split()[1])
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


def main():
    out, java, libs, jars = sys.argv[1], sys.argv[2], sys.argv[3], dict(a.split("=", 1) for a in sys.argv[4:])
    javac = os.path.join(java, "bin", "javac")
    work = tempfile.mkdtemp()
    want = re.compile(r"(joml|jspecify|fastutil|slf4j-api|logging-\d|lwjgl|tracy|datafixer|guava|authlib|brigadier)")
    libraries = [p for p in glob.glob(os.path.join(libs, "**", "*.jar"), recursive=True) if want.search(os.path.basename(p)) and "natives" not in p]
    entries = []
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
            files = glob.glob(os.path.join(HERE, "src", "net", "crystall", "metal", "*.java"))
            files += [os.path.join(SHARED, "CM.java"), os.path.join(SHARED, "Recorder.java")]
            for f in files:
                text = resolve(choose(read(f), version), classes)
                text = text.replace("net.minecraft.client.util.TextureAllocationException", "IllegalStateException")
                if "WINDOW_ERROR" in text:
                    text = text.replace("WINDOW_ERROR", "com.mojang.blaze3d.GLFWErrorCapture.Error")
                open(os.path.join(src, os.path.basename(f)), "w", encoding="utf-8").write(text)
            cp = [readable(jar, w)]
            own = "3.4" if version == "26.3" else "3.3"
            cp += sorted(libraries, reverse=True)
            args = os.path.join(w, "args")
            open(args, "w", encoding="utf-8").write("\n".join('"%s"' % a.replace("\\", "/") for a in [
                "--release", "21", "-encoding", "UTF-8", "-nowarn", "-proc:none", "-d", cls, "-cp", os.pathsep.join(cp)] + glob.glob(src + "/*.java")))
            r = subprocess.run([javac, "-J-Duser.language=en", "@" + args], capture_output=True, text=True)
            print(version, "javac", r.returncode, r.stderr[-6000:].replace(src, ""))
            if r.returncode:
                sys.exit(1)
            names = []
            for p in sorted(glob.glob(cls + "/net/crystall/metal/*.class")):
                name = os.path.relpath(p, cls).replace(os.sep, "/")[:-6].replace("/", ".")
                names.append(name)
                entries.append(("crystall/%s/%s.bin" % (version, name), open(p, "rb").read()))
            entries.append(("crystall/%s/known.txt" % version, known(jar)))
            entries.append(("crystall/%s/classes.txt" % version, "\n".join(names).encode()))
        cls = os.path.join(work, "agent")
        subprocess.run([javac, "--release", "21", "-encoding", "UTF-8", "-d", cls, os.path.join(HERE, "agent/net/crystall/metal/agent/MetalAgent.java")], check=True)
        entries.append(("net/crystall/metal/agent/MetalAgent.class", open(os.path.join(cls, "net/crystall/metal/agent/MetalAgent.class"), "rb").read()))
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nPremain-Class: net.crystall.metal.agent.MetalAgent\nCan-Redefine-Classes: true\n\n")
            for name, data in entries:
                z.writestr(name, data)
        print("made", out, os.path.getsize(out))
    finally:
        shutil.rmtree(work, ignore_errors=True)


main()
