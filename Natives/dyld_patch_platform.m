#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <libgen.h>
#include <mach-o/fat.h>
#include <mach-o/fixup-chains.h>
#include <mach-o/loader.h>
#include <sys/mman.h>
#include <sys/stat.h>

extern int dyld_get_active_platform();

#define PL_MAX_DYLIBS 256

typedef struct {
    struct dylib_command *command;
    void *handle;   // the loaded system library, NULL if it is not a system library or it does not exist on iOS
    BOOL system;    // /System/Library/... or /usr/lib/...
} PLDylibRef;

typedef struct {
    PLDylibRef dylibs[PL_MAX_DYLIBS];
    int count;
    int weakenedLibraries;
    int weakenedSymbols;
    char firstMissing[8][128];
} PLWeakenState;

static BOOL PLIsDylibCommand(uint32_t cmd) {
    return cmd == LC_LOAD_DYLIB || cmd == LC_LOAD_WEAK_DYLIB || cmd == LC_REEXPORT_DYLIB ||
        cmd == LC_LAZY_LOAD_DYLIB || cmd == LC_LOAD_UPWARD_DYLIB;
}

static const char *PLDylibName(struct dylib_command *dylib) {
    return (const char *)dylib + dylib->dylib.name.offset;
}

// Whether a symbol imported from library number `ordinal` (1-based) is missing on this device.
// Only system libraries are checked: the mod's own libraries are loaded by the mod itself.
static BOOL PLSymbolIsMissing(PLWeakenState *state, int ordinal, const char *name) {
    if (ordinal < 1 || ordinal > state->count) return NO;
    PLDylibRef *ref = &state->dylibs[ordinal - 1];
    if (!ref->system) return NO;
    if (ref->handle && dlsym(ref->handle, name[0] == '_' ? name + 1 : name)) return NO;
    if (state->weakenedSymbols < 8) {
        snprintf(state->firstMissing[state->weakenedSymbols], sizeof(state->firstMissing[0]), "%s", name);
    }
    state->weakenedSymbols++;
    return YES;
}

static BOOL PLReadUleb(const uint8_t **p, const uint8_t *end, uint64_t *value) {
    uint64_t result = 0;
    int shift = 0;
    while (*p < end) {
        uint8_t byte = *(*p)++;
        if (shift < 64) result |= (uint64_t)(byte & 0x7F) << shift;
        shift += 7;
        if (!(byte & 0x80)) {
            *value = result;
            return YES;
        }
    }
    return NO;
}

// Old-style imports (LC_DYLD_INFO): sets the weak-import flag on binds of missing symbols.
static void PLWeakenBindOpcodes(PLWeakenState *state, uint8_t *start, uint8_t *end) {
    const uint8_t *p = start;
    int ordinal = 0;
    while (p < end) {
        uint8_t *opcodePtr = (uint8_t *)p;
        uint8_t byte = *p++;
        uint8_t opcode = byte & BIND_OPCODE_MASK, imm = byte & BIND_IMMEDIATE_MASK;
        uint64_t value;
        switch (opcode) {
            case BIND_OPCODE_DONE:
            case BIND_OPCODE_SET_TYPE_IMM:
            case BIND_OPCODE_DO_BIND:
                break;
            case BIND_OPCODE_SET_DYLIB_ORDINAL_IMM:
                ordinal = imm;
                break;
            case BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB:
                if (!PLReadUleb(&p, end, &value)) return;
                ordinal = (int)value;
                break;
            case BIND_OPCODE_SET_DYLIB_SPECIAL_IMM:
                ordinal = 0; // self, main executable or flat lookup: never a system library
                break;
            case BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM: {
                const char *name = (const char *)p;
                const uint8_t *nul = memchr(p, 0, end - p);
                if (!nul) return;
                p = nul + 1;
                if (!(imm & BIND_SYMBOL_FLAGS_WEAK_IMPORT) && PLSymbolIsMissing(state, ordinal, name)) {
                    *opcodePtr |= BIND_SYMBOL_FLAGS_WEAK_IMPORT;
                }
                break;
            }
            case BIND_OPCODE_SET_ADDEND_SLEB:
            case BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB:
            case BIND_OPCODE_ADD_ADDR_ULEB:
            case BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB:
                if (!PLReadUleb(&p, end, &value)) return;
                break;
            case BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED:
                break;
            case BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB:
                if (!PLReadUleb(&p, end, &value) || !PLReadUleb(&p, end, &value)) return;
                break;
            default:
                return; // threaded binds and unknown opcodes: leave the rest untouched
        }
    }
}

// New-style imports (LC_DYLD_CHAINED_FIXUPS): sets the weak_import bit of missing symbols.
static void PLWeakenChainedImports(PLWeakenState *state, uint8_t *data, uint32_t size) {
    if (size < sizeof(struct dyld_chained_fixups_header)) return;
    struct dyld_chained_fixups_header *header = (struct dyld_chained_fixups_header *)data;
    if (header->symbols_format != 0) return; // compressed names: not used by normal builds
    if (header->symbols_offset >= size || header->imports_offset >= size) return;
    const char *symbols = (const char *)data + header->symbols_offset;
    size_t symbolsSize = size - header->symbols_offset;
    uint8_t *imports = data + header->imports_offset;

    for (uint32_t i = 0; i < header->imports_count; i++) {
        int ordinal;
        uint32_t nameOffset;
        if (header->imports_format == DYLD_CHAINED_IMPORT) {
            struct dyld_chained_import *import = (struct dyld_chained_import *)imports + i;
            if ((uint8_t *)(import + 1) > data + size) return;
            if (import->weak_import) continue;
            ordinal = import->lib_ordinal > 0xF0 ? 0 : import->lib_ordinal;
            nameOffset = import->name_offset;
            if (nameOffset < symbolsSize && PLSymbolIsMissing(state, ordinal, symbols + nameOffset)) {
                import->weak_import = 1;
            }
        } else if (header->imports_format == DYLD_CHAINED_IMPORT_ADDEND) {
            struct dyld_chained_import_addend *import = (struct dyld_chained_import_addend *)imports + i;
            if ((uint8_t *)(import + 1) > data + size) return;
            if (import->weak_import) continue;
            ordinal = import->lib_ordinal > 0xF0 ? 0 : import->lib_ordinal;
            nameOffset = import->name_offset;
            if (nameOffset < symbolsSize && PLSymbolIsMissing(state, ordinal, symbols + nameOffset)) {
                import->weak_import = 1;
            }
        } else if (header->imports_format == DYLD_CHAINED_IMPORT_ADDEND64) {
            struct dyld_chained_import_addend64 *import = (struct dyld_chained_import_addend64 *)imports + i;
            if ((uint8_t *)(import + 1) > data + size) return;
            if (import->weak_import) continue;
            ordinal = import->lib_ordinal > 0xFFF0 ? 0 : import->lib_ordinal;
            nameOffset = import->name_offset;
            if (nameOffset < symbolsSize && PLSymbolIsMissing(state, ordinal, symbols + nameOffset)) {
                import->weak_import = 1;
            }
        } else {
            return;
        }
    }
}

// Libraries built for macOS link frameworks and call functions iOS does not have (AppKit, OpenGL,
// screen capture...), and dyld refuses to load them for that alone, even when that code is never
// run, for example FFmpeg's screen recorder. Here every system library and imported function is
// looked up on this device; the missing ones become optional (weak), so they read as NULL instead.
static BOOL PLWeakenMissingImports(const char *path, uint8_t *slice, size_t sliceSize) {
    struct mach_header_64 *header = (struct mach_header_64 *)slice;
    PLWeakenState *state = calloc(1, sizeof(PLWeakenState));
    if (!state) return NO;
    BOOL changed = NO;

    struct load_command *command = (struct load_command *)(slice + sizeof(struct mach_header_64));
    for (uint32_t i = 0; i < header->ncmds && state->count < PL_MAX_DYLIBS; i++) {
        if (PLIsDylibCommand(command->cmd)) {
            struct dylib_command *dylib = (struct dylib_command *)command;
            const char *name = PLDylibName(dylib);
            PLDylibRef *ref = &state->dylibs[state->count++];
            ref->command = dylib;
            ref->system = strncmp(name, "/System/Library/", 16) == 0 || strncmp(name, "/usr/lib/", 9) == 0;
            if (ref->system) {
                ref->handle = dlopen(name, RTLD_LAZY | RTLD_LOCAL | RTLD_NOLOAD);
                if (!ref->handle) ref->handle = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
                if (!ref->handle && command->cmd == LC_LOAD_DYLIB) {
                    command->cmd = LC_LOAD_WEAK_DYLIB;
                    state->weakenedLibraries++;
                    changed = YES;
                    NSLog(@"[Crystall] %s: %s does not exist on iOS, made it optional", basename((char *)path), name);
                }
            }
        }
        command = (struct load_command *)((uint8_t *)command + command->cmdsize);
    }

    int weakenedBefore = state->weakenedSymbols;
    command = (struct load_command *)(slice + sizeof(struct mach_header_64));
    for (uint32_t i = 0; i < header->ncmds; i++) {
        if (command->cmd == LC_DYLD_CHAINED_FIXUPS) {
            struct linkedit_data_command *fixups = (struct linkedit_data_command *)command;
            if ((size_t)fixups->dataoff + fixups->datasize <= sliceSize) {
                PLWeakenChainedImports(state, slice + fixups->dataoff, fixups->datasize);
            }
        } else if (command->cmd == LC_DYLD_INFO || command->cmd == LC_DYLD_INFO_ONLY) {
            struct dyld_info_command *info = (struct dyld_info_command *)command;
            if ((size_t)info->bind_off + info->bind_size <= sliceSize) {
                PLWeakenBindOpcodes(state, slice + info->bind_off, slice + info->bind_off + info->bind_size);
            }
            if ((size_t)info->lazy_bind_off + info->lazy_bind_size <= sliceSize) {
                PLWeakenBindOpcodes(state, slice + info->lazy_bind_off, slice + info->lazy_bind_off + info->lazy_bind_size);
            }
        }
        command = (struct load_command *)((uint8_t *)command + command->cmdsize);
    }
    if (state->weakenedSymbols > weakenedBefore) {
        changed = YES;
        NSMutableArray *examples = [NSMutableArray new];
        for (int i = 0; i < MIN(state->weakenedSymbols, 8); i++) {
            [examples addObject:@(state->firstMissing[i])];
        }
        NSLog(@"[Crystall] %s: made %d functions that iOS lacks optional (%@%@)", basename((char *)path),
            state->weakenedSymbols, [examples componentsJoinedByString:@", "], state->weakenedSymbols > 8 ? @", ..." : @"");
    }

    for (int i = 0; i < state->count; i++) {
        if (state->dylibs[i].handle) dlclose(state->dylibs[i].handle);
    }
    free(state);
    return changed;
}

static BOOL PLPatchMachOPlatformForSlice(const char *path, struct mach_header_64 *header, size_t sliceSize) {
    uint8_t *imageHeaderPtr = (uint8_t*)header + sizeof(struct mach_header_64);
    BOOL patched = NO;

    struct load_command *command = (struct load_command *)imageHeaderPtr;
    for(int i = 0; i < header->ncmds; i++) {
        if (command->cmd == LC_BUILD_VERSION) {
            struct build_version_command *buildver = (struct build_version_command *)command;
            int activePlatform = dyld_get_active_platform();
            if (buildver->platform != activePlatform) {
                buildver->platform = activePlatform; // set to current platform
                patched = YES;
            }
        } else if (PLIsDylibCommand(command->cmd)) {
            struct dylib_command *dylib = (struct dylib_command *)command;
            char *dylibName = (void *)dylib + dylib->dylib.name.offset;
            char *verPtr = strstr(dylibName, "/Versions/");
            if (verPtr) {
                // Remove "/Versions/X": iOS frameworks are flat
                int lastComponentLen = strlen(dylibName) - (verPtr - dylibName) - 11;
                memmove(verPtr, verPtr + 11, lastComponentLen);
                verPtr[lastComponentLen] = '\0';
                patched = YES;
            }
        }
        command = (struct load_command *)((void *)command + command->cmdsize);
    }
    // Runs every time (it changes nothing once done), so libraries patched by older Crystall
    // versions, which only fixed the platform, get it too
    patched |= PLWeakenMissingImports(path, (uint8_t *)header, sliceSize);
    return patched;
}


// Remembers the sibling libraries a library loads by itself (@rpath/..., @loader_path/...), so they
// can be patched before dyld loads them: dyld does that without going through the dlopen hook.
static void PLCollectSiblingDependencies(const char *path, struct mach_header_64 *header, NSMutableArray<NSString *> *out) {
    NSString *dir = @(path).stringByDeletingLastPathComponent;
    struct load_command *command = (struct load_command *)((uint8_t *)header + sizeof(struct mach_header_64));
    for (uint32_t i = 0; i < header->ncmds; i++) {
        if (PLIsDylibCommand(command->cmd)) {
            const char *name = PLDylibName((struct dylib_command *)command);
            if (name[0] == '@') {
                NSString *sibling = [dir stringByAppendingPathComponent:@(name).lastPathComponent];
                if (![out containsObject:sibling]) [out addObject:sibling];
            }
        }
        command = (struct load_command *)((uint8_t *)command + command->cmdsize);
    }
}

static BOOL PLPatchMachOFile(const char *path, NSMutableSet<NSString *> *visited, int depth);

BOOL PLPatchMachOPlatformForFile(const char *path) {
    @autoreleasepool {
        return PLPatchMachOFile(path, [NSMutableSet new], 0);
    }
}

static BOOL PLPatchMachOFile(const char *path, NSMutableSet<NSString *> *visited, int depth) {
    if (depth > 16 || [visited containsObject:@(path)]) return NO;
    [visited addObject:@(path)];
    NSMutableArray<NSString *> *siblings = [NSMutableArray new];

    int fd = open(path, O_RDWR, (mode_t)0600);
    if (fd == -1) return NO;
    struct stat s;
    fstat(fd, &s);
    if (s.st_size < (off_t)sizeof(struct mach_header_64)) {
        close(fd);
        return NO;
    }

    void *map = mmap(NULL, s.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (map == MAP_FAILED) {
        close(fd);
        return NO;
    }

    BOOL patched = NO;
    uint32_t magic = *(uint32_t *)map;
    if (magic == FAT_CIGAM) {
        // Find compatible slice
        struct fat_header *header = (struct fat_header *)map;
        struct fat_arch *arch = (struct fat_arch *)(map + sizeof(struct fat_header));
        for (int i = 0; i < OSSwapInt32(header->nfat_arch); i++) {
            uint32_t offset = OSSwapInt32(arch->offset), size = OSSwapInt32(arch->size);
            if (OSSwapInt32(arch->cputype) == CPU_TYPE_ARM64 && (off_t)offset + size <= s.st_size) {
                NSLog(@"[Crystall] Patching %s", path);
                patched |= PLPatchMachOPlatformForSlice(path, (struct mach_header_64 *)(map + offset), size);
                PLCollectSiblingDependencies(path, (struct mach_header_64 *)(map + offset), siblings);
            }
            arch = (struct fat_arch *)((void *)arch + sizeof(struct fat_arch));
        }
    } else if (magic == MH_MAGIC_64 && ((struct mach_header_64 *)map)->cputype == CPU_TYPE_ARM64) {
        patched = PLPatchMachOPlatformForSlice(path, (struct mach_header_64 *)map, s.st_size);
        PLCollectSiblingDependencies(path, (struct mach_header_64 *)map, siblings);
    }

    if (patched) msync(map, s.st_size, MS_SYNC);
    munmap(map, s.st_size);
    close(fd);

    for (NSString *sibling in siblings) {
        if ([NSFileManager.defaultManager fileExistsAtPath:sibling]) {
            PLPatchMachOFile(sibling.fileSystemRepresentation, visited, depth + 1);
        }
    }
    return patched;
}
