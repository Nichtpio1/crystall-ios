#!/usr/bin/env python3
"""games_engine.py <engine Madeira.app> <Crystall.app> <engine.json> <mach-o list> <added list>

Puts the Crystall Games engine (github.com/Nichtpio1/crystall-games, a fork of BCD) into Crystall.app, for
Minecraft Legends, Dungeons and Dungeons II (CrystallGames.m loads it):
- the engine app's files go beside Crystall's (its code finds them through Bundle.main, which is Crystall);
  .lproj folders are merged file by file, any other name both apps have stops the merge
- its frameworks go to Crystall.app/GamesFrameworks
- its executable becomes Crystall.app/CrystallGamesEngine.dylib: @executable_path references point at
  @loader_path/GamesFrameworks, and the Mach-O header turns it into a dylib (filetype, a one-page
  __PAGEZERO, an LC_ID_DYLIB), the way LiveContainer runs an app inside another
- Info.plist gets what the engine's code needs (Steam's download hosts, background audio and tasks, the
  local network text); the engine's own Info.plist is kept as CrystallGamesEngine.plist (its version)
Every path it adds goes to <added list> (relative to Crystall.app), every Mach-O to <mach-o list> for ldid.
Any problem raises; games_engine.sh then removes everything that was added.
"""
import json, os, plistlib, shutil, struct, subprocess, sys

engine, app, engine_json, macho_list, added_list = sys.argv[1:6]
added = []
# Also used for Crystall NX (nx_engine.sh), with these set: the engine app's executable, the names it gets in
# Crystall.app, and whether a name both apps have is left out (Crystall's file stays) instead of stopping
EXE = os.environ.get('ENGINE_EXE', 'Madeira')
DYLIB = os.environ.get('ENGINE_DYLIB', 'CrystallGamesEngine.dylib')
FRAMEWORKS = os.environ.get('ENGINE_FRAMEWORKS', 'GamesFrameworks')
PLIST = os.environ.get('ENGINE_PLIST', 'CrystallGamesEngine.plist')
SKIP_CONFLICTS = os.environ.get('ENGINE_SKIP_CONFLICTS') == '1'
skipped = []

def record(rel):
    added.append(rel)
    with open(added_list, 'a') as f:
        f.write(rel + '\n')

SKIP = {EXE, 'Info.plist', 'Assets.car', '_CodeSignature', 'embedded.mobileprovision', 'PlugIns', 'Frameworks',
        'SC_Info', 'PkgInfo', 'LaunchScreen.storyboardc', 'Base.lproj'}

# ---- the files -----------------------------------------------------------------------------------
conflicts, merged_lproj = [], 0
for name in sorted(os.listdir(engine)):
    if name in SKIP or name.startswith('AppIcon') or name.endswith('.dSYM') or name.startswith('.'):
        continue
    src, dst = os.path.join(engine, name), os.path.join(app, name)
    if name.endswith('.lproj') and os.path.isdir(src):
        if not os.path.exists(dst):
            os.makedirs(dst)
            record(name)
        for entry in os.listdir(src):
            if not os.path.exists(os.path.join(dst, entry)):
                s = os.path.join(src, entry)
                (shutil.copytree if os.path.isdir(s) else shutil.copy2)(s, os.path.join(dst, entry))
                if name not in added:
                    record(os.path.join(name, entry))
                merged_lproj += 1
        continue
    if os.path.lexists(dst):
        conflicts.append(name)
        continue
    if os.path.isdir(src) and not os.path.islink(src):
        shutil.copytree(src, dst, symlinks=True)
    else:
        shutil.copy2(src, dst, follow_symlinks=False)
    record(name)
if conflicts and SKIP_CONFLICTS:
    skipped = conflicts
elif conflicts:
    raise SystemExit('names both apps use: ' + ', '.join(conflicts))

# ---- Crystall's own settings for its games ---------------------------------------------------------
# The engine takes a rule with a higher version over by itself, unless the player changed the game's settings
recipes = os.path.join(app, 'recommendations.json')
if 'recommendations.json' in added and not SKIP_CONFLICTS:
    with open(recipes, encoding='utf-8') as f:
        listed = json.load(f)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'games_recommended.json'), encoding='utf-8') as f:
        ours = json.load(f)
    for rule in listed['rules']:
        if rule['id'] in ours and ours[rule['id']]['version'] > rule['version']:
            rule.update(ours[rule['id']])
            print('settings of', rule['id'], 'version', rule['version'])
    listed['version'] += sum(rule['version'] for rule in ours.values())
    with open(recipes, 'w', encoding='utf-8') as f:
        json.dump(listed, f, ensure_ascii=False, indent=2)

frameworks = os.path.join(engine, 'Frameworks')
if os.path.isdir(frameworks) and os.listdir(frameworks):
    shutil.copytree(frameworks, os.path.join(app, FRAMEWORKS), symlinks=True)
    record(FRAMEWORKS)

# ---- the executable as a dylib -------------------------------------------------------------------
dylib = os.path.join(app, DYLIB)
shutil.copy2(os.path.join(engine, EXE), dylib)
record(DYLIB)
subprocess.run(['codesign', '--remove-signature', dylib], check=False, capture_output=True)

def load_commands(path):
    out = subprocess.run(['otool', '-l', path], check=True, capture_output=True, text=True).stdout.splitlines()
    rpaths, dylibs = [], []
    for i, line in enumerate(out):
        s = line.strip()
        if s == 'cmd LC_RPATH':
            rpaths.append(out[i + 2].strip().split(' ', 1)[1].rsplit(' (offset', 1)[0])
        elif s in ('cmd LC_LOAD_DYLIB', 'cmd LC_LOAD_WEAK_DYLIB', 'cmd LC_REEXPORT_DYLIB', 'cmd LC_LAZY_LOAD_DYLIB'):
            dylibs.append(out[i + 2].strip().split(' ', 1)[1].rsplit(' (offset', 1)[0])
    return rpaths, dylibs

def moved(path):
    return path.replace('@executable_path/Frameworks', '@loader_path/' + FRAMEWORKS).replace('@executable_path', '@loader_path')

rpaths, dylibs = load_commands(dylib)
args = []
for r in rpaths:
    if '@executable_path' in r:
        args += ['-rpath', r, moved(r)]
for d in dylibs:
    if '@executable_path' in d:
        args += ['-change', d, moved(d)]
if not any(r.startswith('@loader_path/' + FRAMEWORKS) or moved(r).startswith('@loader_path/' + FRAMEWORKS) for r in rpaths):
    args += ['-add_rpath', '@loader_path/' + FRAMEWORKS]
if args:
    subprocess.run(['install_name_tool'] + args + [dylib], check=True, capture_output=True)

MH_MAGIC_64, MH_EXECUTE, MH_DYLIB = 0xfeedfacf, 2, 6
LC_SEGMENT_64, LC_ID_DYLIB = 0x19, 0xd
data = bytearray(open(dylib, 'rb').read())
magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from('<IiiIIIII', data, 0)
if magic != MH_MAGIC_64 or filetype != MH_EXECUTE:
    raise SystemExit('the engine executable is not a 64-bit Mach-O executable (magic %x, type %d)' % (magic, filetype))
off, first_section, has_id = 32, len(data), False
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from('<II', data, off)
    if cmd == LC_SEGMENT_64:
        segname = bytes(data[off + 8:off + 24]).rstrip(b'\0')
        vmaddr, vmsize = struct.unpack_from('<QQ', data, off + 24)
        if segname == b'__PAGEZERO' and vmaddr == 0:
            # one page just below __TEXT instead of the low 4 GB, which a dylib cannot have
            struct.pack_into('<QQ', data, off + 24, vmsize - 0x4000, 0x4000)
        nsects = struct.unpack_from('<I', data, off + 64)[0]
        for k in range(nsects):
            sect_offset = struct.unpack_from('<I', data, off + 72 + k * 80 + 48)[0]
            if sect_offset:
                first_section = min(first_section, sect_offset)
    elif cmd == LC_ID_DYLIB:
        has_id = True
    off += cmdsize
if not has_id:
    name = ('@rpath/' + DYLIB).encode() + b'\0'
    size = (24 + len(name) + 7) // 8 * 8
    if off + size > first_section:
        raise SystemExit('no room in the Mach-O header for LC_ID_DYLIB (%d bytes free)' % (first_section - off))
    command = struct.pack('<IIIIII', LC_ID_DYLIB, size, 24, 2, 0x10000, 0x10000) + name
    data[off:off + size] = command.ljust(size, b'\0')
    ncmds, sizeofcmds = ncmds + 1, sizeofcmds + size
flags = (flags | 0x100000) & ~0x200000   # MH_NO_REEXPORTED_DYLIBS, not MH_PIE
struct.pack_into('<IiiIIIII', data, 0, magic, cputype, cpusub, MH_DYLIB, ncmds, sizeofcmds, flags, reserved)
open(dylib, 'wb').write(data)

# ---- Info.plist ----------------------------------------------------------------------------------
with open(os.path.join(engine, 'Info.plist'), 'rb') as f:
    einfo = plistlib.load(f)
shutil.copy2(os.path.join(engine, 'Info.plist'), os.path.join(app, PLIST))
record(PLIST)
info_path = os.path.join(app, 'Info.plist')
raw = open(info_path, 'rb').read()
fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
info = plistlib.loads(raw)
crystall_id, engine_id = info.get('CFBundleIdentifier', ''), einfo.get('CFBundleIdentifier', '')

def union(key, values):
    have = list(info.get(key, []))
    for v in values:
        if v not in have:
            have.append(v)
    if have:
        info[key] = have

ats = info.setdefault('NSAppTransportSecurity', {})
if not ats.get('NSAllowsArbitraryLoads'):
    domains = ats.setdefault('NSExceptionDomains', {})
    for host, rule in einfo.get('NSAppTransportSecurity', {}).get('NSExceptionDomains', {}).items():
        domains.setdefault(host, rule)
union('UIBackgroundModes', einfo.get('UIBackgroundModes', []))
# BCD reads the allowed task names from Info.plist and builds its own from them; they start with the app's ID
union('BGTaskSchedulerPermittedIdentifiers',
      [crystall_id + t[len(engine_id):] if engine_id and t.startswith(engine_id) else t
       for t in einfo.get('BGTaskSchedulerPermittedIdentifiers', [])])
union('NSBonjourServices', einfo.get('NSBonjourServices', []))
union('LSApplicationQueriesSchemes', einfo.get('LSApplicationQueriesSchemes', []))
for key in ('NSLocalNetworkUsageDescription', 'NSPhotoLibraryAddUsageDescription', 'GCSupportsGameMode', 'LSSupportsGameMode',
            'CADisableMinimumFrameDurationOnPhone', 'UIApplicationSupportsIndirectInputEvents',
            'GCSupportedGameControllers', 'GCSupportsControllerUserInteraction'):
    if key in einfo and key not in info:
        info[key] = einfo[key]
# Any privacy text the engine has and Crystall lacks: iOS ends the app the moment it touches such a service
# without one (Crystall NX's controller code opens Bluetooth: abort_with_payload in CoreBluetooth, 1.0b40-1.0b45)
for key, value in einfo.items():
    if key.startswith('NS') and key.endswith('UsageDescription') and key not in info:
        info[key] = value
        print('privacy text from the engine: ' + key)
open(info_path, 'wb').write(plistlib.dumps(info, fmt=fmt, sort_keys=False))

# ---- Mach-O files for ldid -----------------------------------------------------------------------
MAGICS = {b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xfe\xed\xfa\xcf'}

def files_of(rel):
    top = os.path.join(app, rel)
    if os.path.islink(top):
        return
    if os.path.isfile(top):
        yield top
        return
    for root, _, files in os.walk(top):
        for f in files:
            p = os.path.join(root, f)
            if os.path.isfile(p) and not os.path.islink(p):
                yield p

machos, size = [], 0
for rel in added:
    for p in files_of(rel):
        size += os.path.getsize(p)
        with open(p, 'rb') as fh:
            if fh.read(4) in MAGICS:
                machos.append(os.path.relpath(p, app))
with open(macho_list, 'w') as f:
    f.write(''.join(m + '\n' for m in machos))

meta = json.load(open(engine_json)) if os.path.exists(engine_json) else {}
if skipped:
    print('left out (Crystall has these names): ' + ', '.join(skipped))
print('engine build %s (%s): %d items, %d .lproj files, %d Mach-O files, %d MB' % (
    meta.get('build', einfo.get('CFBundleVersion', '?')), meta.get('commit', '?')[:8], len(added), merged_lproj, len(machos), size >> 20))
