#include <dirent.h>
#include <dlfcn.h>
#include <os/proc.h>
#include <errno.h>
#include <execinfo.h>
#include <pthread.h>
#include <signal.h>
#include <libgen.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "utils.h"

#import "authenticator/BaseAuthenticator.h"
#import "ios_uikit_bridge.h"
#import "CrystallCloud.h"
#import "CrystallMod.h"
#import "CrystallBenchmark.h"
#import "CrystallBuiltInJIT.h"
#import "JavaLauncher.h"
#import "LauncherPreferences.h"
#import "MinecraftOptionUtils.h"
#import "PLLogOutputView.h"
#import "PLProfiles.h"
#import "UnzipKit.h"

#define fm NSFileManager.defaultManager

extern char **environ;

BOOL validateVirtualMemorySpace(size_t size) {
    size <<= 20; // convert to MB
    void *map = mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    // check if process successfully maps and unmaps a contiguous range
    if(map == MAP_FAILED || munmap(map, size) != 0)
        return NO;
    return YES;
}

// Native code that gives up (an uncaught C++ exception such as std::bad_alloc, a failed assertion)
// ends the app with abort(): before that, write which thread it was and the native call stack to
// the log, so a crash inside the renderer or the shader libraries shows where it happened.
static void logAbort(int sig) {
    char threadName[64] = {0};
    pthread_getname_np(pthread_self(), threadName, sizeof(threadName));
    dprintf(STDERR_FILENO, "[Crash] abort() on thread \"%s\", native call stack:\n", threadName);
    void *frames[64];
    int count = backtrace(frames, 64);
    backtrace_symbols_fd(frames, count, STDERR_FILENO);
    signal(SIGABRT, SIG_DFL);
    raise(SIGABRT);
}

// How much address space the app can still reserve (in MB), counted in 64 MB pieces. The pieces are
// only reserved (no access), so this costs no memory, and they are all given back at the end.
int freeAddressSpaceMB(void) {
    const size_t piece = 64ull << 20;
    static void *pieces[2048];
    int count = 0;
    while (count < 2048) {
        void *map = mmap(0, piece, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (map == MAP_FAILED) break;
        pieces[count++] = map;
    }
    for (int i = 0; i < count; i++) {
        munmap(pieces[i], piece);
    }
    return count * 64;
}

void init_loadDefaultEnv() {
    /* Define default env */

    // Silent Caciocavallo NPE error in locating Android-only lib
    setenv("LD_LIBRARY_PATH", "", 1);

    // Ignore mipmap for performance(?) seems does not affect iOS
    //setenv("LIBGL_MIPMAP", "3", 1);

    // Disable overloaded functions hack for Minecraft 1.17+
    setenv("LIBGL_NOINTOVLHACK", "1", 1);

    // Fix white color on banner and sheep, since GL4ES 1.1.5
    setenv("LIBGL_NORMALIZE", "1", 1);

    // Override OpenGL version to 4.1 for Zink
    setenv("MESA_GL_VERSION_OVERRIDE", "4.1", 1);

    // Runs JVM in a separate thread
    setenv("HACK_IGNORE_START_ON_FIRST_THREAD", "1", 1);
}

void init_loadCustomEnv() {
    // Sodium stops the game when it sees this variable (its PojavLauncher check, which the
    // "Podium" mod used to switch off). Crystall never needs it, so make sure it is not set.
    unsetenv("POJAV_RENDERER");
    NSString *envvars = getPrefObject(@"java.env_variables");
    if (envvars == nil) return;
    NSLog(@"[JavaLauncher] Reading custom environment variables");
    for (NSString *line in [envvars componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (![line containsString:@"="]) {
            NSLog(@"[JavaLauncher] Warning: skipped empty value custom env variable: %@", line);
            continue;
        }
        NSRange range = [line rangeOfString:@"="];
        NSString *key = [line substringToIndex:range.location];
        NSString *value = [line substringFromIndex:range.location+range.length];
        if ([key isEqualToString:@"POJAV_RENDERER"]) {
            NSLog(@"[JavaLauncher] Skipped custom env variable %@: Sodium refuses to run with it", key);
            continue;
        }
        setenv(key.UTF8String, value.UTF8String, 1);
        NSLog(@"[JavaLauncher] Added custom env variable: %@", line);
    }
}

void init_loadCustomJvmFlags(int* argc, const char** argv, BOOL withoutG1) {
    NSString *jvmargs = [PLProfiles resolveKeyForCurrentProfile:@"javaArgs"];
    if (jvmargs == nil) return;
    // Make the separator happy
    jvmargs = [jvmargs stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    jvmargs = [@" " stringByAppendingString:jvmargs];

    NSLog(@"[JavaLauncher] Reading custom JVM flags");
    NSArray *argsToPurge = @[@"Xms", @"Xmx", @"d32", @"d64"];
    if (withoutG1) argsToPurge = [argsToPurge arrayByAddingObject:@"XX:+UseG1GC"];
    for (NSString *arg in [jvmargs componentsSeparatedByString:@" -"]) {
        NSString *jvmarg = [arg stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (jvmarg.length == 0) continue;
        BOOL ignore = NO;
        for (NSString *argToPurge in argsToPurge) {
            if ([jvmarg hasPrefix:argToPurge]) {
                NSLog(@"[JavaLauncher] Ignored JVM flag: -%@", jvmarg);
                ignore = YES;
                break;
            }
        }
        if (ignore) continue;

        ++*argc;
        argv[*argc] = [@"-" stringByAppendingString:jvmarg].UTF8String;

        NSLog(@"[JavaLauncher] Added custom JVM flag: %s", argv[*argc]);
    }
}

// Minecraft 1.21.6 rewrote cloud rendering to read a buffer texture in its core shaders
// (checked: 1.21.1 does not, 1.21.8 and newer do). Use the vanilla release date to detect it,
// since modded versions (Fabric etc.) carry the loader's date instead.
static BOOL versionUsesBufferTextures(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *metadata = launchTarget;
    NSString *vanillaId = metadata[@"inheritsFrom"] ?: metadata[@"id"];
    NSString *releaseTime = nil;
    if (vanillaId.length > 0) {
        NSString *path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), vanillaId];
        NSDictionary *vanilla = parseJSONFromFile(path);
        if ([vanilla isKindOfClass:NSDictionary.class] && !vanilla[@"NSErrorObject"]) {
            releaseTime = vanilla[@"releaseTime"];
        }
    }
    if (!releaseTime && !metadata[@"inheritsFrom"]) {
        releaseTime = metadata[@"releaseTime"];
    }
    if (![releaseTime isKindOfClass:NSString.class] || releaseTime.length < 10) return NO;
    // After 1.21.5 (2025-03-25); "YYYY-MM-DD" compares correctly as a string
    return [[releaseTime substringToIndex:10] compare:@"2025-03-26"] != NSOrderedAscending;
}

// Create brings Flywheel, which draws its machines with buffer textures. ANGLE has none: its shaders did not compile and the
// game froze as soon as one of them was placed
static BOOL modsUseBufferTextures(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return NO;
    NSString *mods = [NSString stringWithFormat:@"%s/instances/%@/%@/mods", getenv("AME_HOME"), getPrefObject(@"general.game_directory"),
        [PLProfiles resolveKeyForCurrentProfile:@"gameDir"]].stringByStandardizingPath;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:mods error:nil]) {
        NSString *lower = file.lowercaseString;
        if ([lower hasSuffix:@".jar"] && ([lower hasPrefix:@"create-"] || [lower hasPrefix:@"create_"] || [lower hasPrefix:@"flywheel"])) return YES;
    }
    return NO;
}

static BOOL librariesContain(NSDictionary *metadata, NSString *prefix) {
    if (![metadata isKindOfClass:NSDictionary.class] || ![metadata[@"libraries"] isKindOfClass:NSArray.class]) return NO;
    for (NSDictionary *library in metadata[@"libraries"]) {
        if ([library isKindOfClass:NSDictionary.class] && [library[@"name"] isKindOfClass:NSString.class] &&
            [library[@"name"] hasPrefix:prefix]) {
            return YES;
        }
    }
    return NO;
}

// Minecraft 26.3 compiles its shaders to SPIR-V and turns them back into GLSL 330 with
// SPIRV-Cross for OpenGL (it needs lwjgl-spvc; 26.2 and older do not). Every one of those
// shaders declares uniform blocks.
static BOOL versionRecompilesShadersWithSPIRVCross(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *metadata = launchTarget;
    NSString *prefix = @"org.lwjgl:lwjgl-spvc:";
    if (librariesContain(metadata, prefix)) return YES;
    NSString *vanillaId = metadata[@"inheritsFrom"];
    if (vanillaId.length == 0) return NO;
    NSString *path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), vanillaId];
    NSDictionary *vanilla = parseJSONFromFile(path);
    return [vanilla isKindOfClass:NSDictionary.class] && !vanilla[@"NSErrorObject"] && librariesContain(vanilla, prefix);
}

// How Crystall Metal draws a version of Minecraft
typedef NS_ENUM(NSInteger, MetalWay) {
    MetalWayNone,     // it can't: MobileGlues
    MetalWayMod,      // the Fabric mod for 1.21.6 to 1.21.11 (mods/crystall-metal)
    MetalWayAgent,    // the agent for 26.1 and later (mods/crystall-metal-26)
    MetalWayLibrary,  // OpenGL drawn with Metal, for everything up to 1.21.11, any mod loader (mods/crystall-gl)
};

static NSString *metalModFor(NSString *version) {
    // 1.21.9 and 1.21.10 share one build of the mod: the drawing classes are the same
    return @{@"1.21.11": @"crystall-metal.jar", @"1.21.10": @"crystall-metal-1.21.10.jar", @"1.21.9": @"crystall-metal-1.21.10.jar",
        @"1.21.8": @"crystall-metal-1.21.8.jar", @"1.21.7": @"crystall-metal-1.21.8.jar", @"1.21.6": @"crystall-metal-1.21.8.jar"}[version];
}

static NSString *metalFile(NSString *name) {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[@"metal" stringByAppendingPathComponent:name]];
}

// What came before 1.0: Classic and the versions before it ("rd-132211", "c0.30_01c"), Infdev, Alpha and Beta
static BOOL isBeforeRelease(NSString *version) {
    for (NSString *start in @[@"rd-", @"c0.", @"inf-", @"a1.", @"b1."]) if ([version hasPrefix:start]) return YES;
    return NO;
}

static MetalWay metalWay(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return MetalWayNone;
    NSString *version = launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"], *mainClass = launchTarget[@"mainClass"];
    if (![version isKindOfClass:NSString.class]) return MetalWayNone;
    NSFileManager *files = NSFileManager.defaultManager;
    NSArray<NSString *> *numbers = [version componentsSeparatedByString:@"."];
    int major = numbers[0].intValue, minor = numbers.count > 1 ? numbers[1].intValue : 0;
    if (major >= 26) return (major > 26 || minor >= 1) && [files fileExistsAtPath:metalFile(@"crystall-metal-agent.jar")] ? MetalWayAgent : MetalWayNone;
    NSString *mod = metalModFor(version);
    if (mod && [mainClass isKindOfClass:NSString.class] && [mainClass containsString:@"fabricmc"] && [files fileExistsAtPath:metalFile(mod)]) return MetalWayMod;
    BOOL library = [files fileExistsAtPath:[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@ RENDERER_NAME_CRYSTALL_GL]];
    return library && (isBeforeRelease(version) || (major == 1 && minor >= 0 && minor <= 21)) ? MetalWayLibrary : MetalWayNone;
}

// Minecraft before 1.17 draws with what OpenGL had built in; the library has to offer that too (mods/crystall-gl/native/old.h)
static BOOL drawsTheOldWay(id launchTarget) {
    NSString *version = [launchTarget isKindOfClass:NSDictionary.class] ? launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"] : nil;
    NSArray<NSString *> *numbers = [version isKindOfClass:NSString.class] ? [version componentsSeparatedByString:@"."] : @[];
    if ([version isKindOfClass:NSString.class] && isBeforeRelease(version)) return YES;
    return numbers.count > 1 && numbers[0].intValue == 1 && numbers[1].intValue < 17;
}

NSString *rendererForLaunch(id launchTarget) {
    NSString *renderer = [PLProfiles resolveKeyForCurrentProfile:@"renderer"];
    BOOL isAngle = [renderer isEqualToString:@ RENDERER_NAME_MTL_ANGLE];
    BOOL isAuto = [renderer isEqualToString:@"auto"];
    if ((isAngle || isAuto) && versionUsesBufferTextures(launchTarget)) {
        // Minecraft 1.21.6+ draws clouds with a buffer texture (isamplerBuffer + texelFetch).
        // ANGLE's Metal backend fails to compile that ("undeclared identifier ANGLE_texelFetch")
        // and the game crashes on start. MobileGlues emulates buffer textures, so use it instead.
        // "auto" is resolved here as well: Minecraft 26.3+ (SDL3) loads the GL library before
        // it sends any context hint, so the later GLFW-hint based switch would come too late.
        return @ RENDERER_NAME_MOBILEGLUES;
    }
    if (isAuto && modsUseBufferTextures(launchTarget)) return @ RENDERER_NAME_MOBILEGLUES;
    if ([renderer isEqualToString:@ RENDERER_NAME_METAL]) {
        // The mod and the agent draw without OpenGL, MobileGlues only stands by. It also draws the versions Metal can't
        return metalWay(launchTarget) == MetalWayLibrary ? @ RENDERER_NAME_CRYSTALL_GL : @ RENDERER_NAME_MOBILEGLUES;
    }
    if ([renderer hasPrefix:@"libOSMesa"] && versionRecompilesShadersWithSPIRVCross(launchTarget)) {
        // The bundled Mesa 21 Zink runs on MoltenVK, which has no transform feedback, so Mesa
        // reports 0 transform feedback buffers and then rejects every uniform block with
        // "invalid xfb_buffer specified 0 is larger than MAX_TRANSFORM_FEEDBACK_BUFFERS - 1 (-1)".
        // Minecraft 26.3 cannot load a single shader that way, so use MobileGlues instead.
        return @ RENDERER_NAME_MOBILEGLUES;
    }
    return renderer;
}

// Whether the instance about to start has mods. Mods may load their own native libraries
// (imgui, FFmpeg for videos, ...), and on devices with TXM those only load while StikDebug stays attached.
static BOOL instanceHasMods(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return NO;
    NSString *gameDir = [NSString stringWithFormat:@"%s/instances/%@/%@",
        getenv("AME_HOME"), getPrefObject(@"general.game_directory"),
        [PLProfiles resolveKeyForCurrentProfile:@"gameDir"]].stringByStandardizingPath;
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:[gameDir stringByAppendingPathComponent:@"mods"] error:nil];
    for (NSString *file in files) {
        if ([file.pathExtension.lowercaseString isEqualToString:@"jar"]) return YES;
    }
    return NO;
}

// Crystall ships an iOS build of JNA's native library, version 5.13.0 (see tweakVersionJson). Newer
// Minecraft versions (26.x) need a newer JNA, whose jar unpacks its macOS library at run time: that
// unsigned library only loads while the dyld bypass is active, mods or not.
static BOOL versionNeedsNewerJNA(id launchTarget) {
    if (![launchTarget isKindOfClass:NSDictionary.class]) return NO;
    NSArray *libraries = launchTarget[@"libraries"];
    if (![libraries isKindOfClass:NSArray.class]) return NO;
    for (NSDictionary *library in libraries) {
        if (![library isKindOfClass:NSDictionary.class]) continue;
        NSString *name = library[@"name"];
        if (![name isKindOfClass:NSString.class] || ![name hasPrefix:@"net.java.dev.jna:jna:"]) continue;
        NSArray<NSString *> *parts = [[name componentsSeparatedByString:@":"][2] componentsSeparatedByString:@"."];
        int major = parts.count > 0 ? parts[0].intValue : 0;
        int minor = parts.count > 1 ? parts[1].intValue : 0;
        int patch = parts.count > 2 ? parts[2].intValue : 0;
        if (major > 5 || (major == 5 && (minor > 13 || (minor == 13 && patch > 0)))) {
            return YES;
        }
    }
    return NO;
}

// MCEF Modern runs Chromium, which cannot work on iOS. Crystall ships a stand-in with the same mod id
// and API that draws pages with iOS web views (mods/crystall-mcef). On Fabric 1.21.11, real MCEF jars
// are moved to mods/crystall-disabled/ and the stand-in takes their place.
// Forge and NeoForge (1.20 and newer) open their own early loading window with GLFW before Minecraft does. That window
// cannot run here: the game hangs on it and never finishes starting (heavy modpacks such as Better MC). With
// earlyWindowControl = false in config/fml.toml, Forge skips it and Minecraft shows its own loading screen instead.
static BOOL isForgeTarget(NSDictionary *launchTarget) {
    NSMutableString *text = [NSMutableString string];
    for (NSString *key in @[@"id", @"inheritsFrom", @"mainClass"]) {
        id value = launchTarget[key];
        if ([value isKindOfClass:NSString.class]) [text appendFormat:@"%@ ", [value lowercaseString]];
    }
    return [text containsString:@"forge"] || [text containsString:@"cpw.mods"] || [text containsString:@"neoforged"];
}

static void disableForgeEarlyWindow(NSString *gameDir, NSDictionary *launchTarget) {
    if (!isForgeTarget(launchTarget)) return;
    NSString *configDir = [gameDir stringByAppendingPathComponent:@"config"];
    NSString *path = [configDir stringByAppendingPathComponent:@"fml.toml"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSRegularExpression *key = [NSRegularExpression regularExpressionWithPattern:@"^([ \\t]*earlyWindowControl[ \\t]*=[ \\t]*)\\S+"
                                                                         options:NSRegularExpressionAnchorsMatchLines error:nil];
    NSString *changed;
    if ([key firstMatchInString:text options:0 range:NSMakeRange(0, text.length)]) {
        changed = [key stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"$1false"];
    } else {
        changed = [text stringByAppendingString:[NSString stringWithFormat:@"%@earlyWindowControl = false\n",
                                                 text.length && ![text hasSuffix:@"\n"] ? @"\n" : @""]];
    }
    if ([changed isEqualToString:text]) return;
    NSError *error;
    [NSFileManager.defaultManager createDirectoryAtPath:configDir withIntermediateDirectories:YES attributes:nil error:nil];
    if ([changed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        NSLog(@"[JavaLauncher] Forge: turned its early loading window off (config/fml.toml), as it cannot open on iOS");
    } else {
        NSLog(@"[JavaLauncher] Forge: could not turn its early loading window off: %@", error.localizedDescription);
    }
}

// Simple Voice Chat brings sound libraries of its own, made for macOS. Where one of them has crashed Java, the mod
// is told to do the same work in Java instead (no noise suppression then). Once for every such crash: whoever sets
// use_natives=true again in its settings file keeps it until it crashes again
static void quietVoiceChat(NSString *gameDir) {
    // Java leaves its report where Crystall stands, which need not be the folder of this profile
    NSString *reports = fm.currentDirectoryPath;
    NSString *marker = [gameDir stringByAppendingPathComponent:@".crystall-voice-crash"];
    double handled = [[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil] doubleValue], newest = 0;
    NSRegularExpression *frame = [NSRegularExpression regularExpressionWithPattern:@"^# C  \\[lib(?:opus4j|rnnoise4j|speex4j|lame4j)\\.dylib"
                                                                           options:NSRegularExpressionAnchorsMatchLines error:nil];
    for (NSString *name in [fm contentsOfDirectoryAtPath:reports error:nil]) {
        if (![name hasPrefix:@"hs_err_pid"]) continue;
        NSString *path = [reports stringByAppendingPathComponent:name];
        double date = [fm attributesOfItemAtPath:path error:nil].fileModificationDate.timeIntervalSince1970;
        if (date <= MAX(handled + 1, newest)) continue;
        NSString *report = [NSString stringWithContentsOfFile:path encoding:NSISOLatin1StringEncoding error:nil];
        if (report && [frame firstMatchInString:report options:0 range:NSMakeRange(0, report.length)]) newest = date;
    }
    if (!newest) return;

    NSString *folder = [gameDir stringByAppendingPathComponent:@"config/voicechat"];
    NSString *path = [folder stringByAppendingPathComponent:@"voicechat-client.properties"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSISOLatin1StringEncoding error:nil] ?: @"";
    NSRegularExpression *key = [NSRegularExpression regularExpressionWithPattern:@"^use_natives[ \\t]*=[^\r\n]*" options:NSRegularExpressionAnchorsMatchLines error:nil];
    NSString *changed = [key firstMatchInString:text options:0 range:NSMakeRange(0, text.length)]
        ? [key stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"use_natives=false"]
        : [text stringByAppendingFormat:@"%@use_natives=false\n", text.length && ![text hasSuffix:@"\n"] ? @"\n" : @""];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    if (![changed writeToFile:path atomically:YES encoding:NSISOLatin1StringEncoding error:nil]) return;
    [[NSString stringWithFormat:@"%.0f", newest] writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"[JavaLauncher] A voice chat sound library crashed Java before: Simple Voice Chat uses its Java code now (use_natives=false)");
}

static void replaceMCEFForIOS(NSString *gameDir, NSDictionary *launchTarget) {
    static NSString *const standInName = @"mcef-modern-crystall-ios.jar";
    NSString *modsDir = [gameDir stringByAppendingPathComponent:@"mods"];
    NSString *installed = [modsDir stringByAppendingPathComponent:standInName];
    NSString *version = launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"];
    NSString *mainClass = launchTarget[@"mainClass"];
    BOOL fabric121_11 = [version isKindOfClass:NSString.class] && [version isEqualToString:@"1.21.11"]
        && [mainClass isKindOfClass:NSString.class] && [mainClass containsString:@"fabricmc"];
    if (!fabric121_11) {
        // The stand-in only works on Fabric 1.21.11 and would stop other versions from starting
        if ([fm fileExistsAtPath:installed]) {
            NSLog(@"[JavaLauncher] Removing the MCEF stand-in: this launch is not Fabric 1.21.11");
            [fm removeItemAtPath:installed error:nil];
        }
        return;
    }

    BOOL usesMCEF = [fm fileExistsAtPath:installed];
    NSString *disabledDir = [modsDir stringByAppendingPathComponent:@"crystall-disabled"];
    for (NSString *file in [fm contentsOfDirectoryAtPath:modsDir error:nil]) {
        NSString *lower = file.lowercaseString;
        if (![lower containsString:@"mcef"] || ![lower hasSuffix:@".jar"] || [file isEqualToString:standInName]) continue;
        usesMCEF = YES;
        [fm createDirectoryAtPath:disabledDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *target = [disabledDir stringByAppendingPathComponent:file];
        [fm removeItemAtPath:target error:nil];
        NSError *error;
        if ([fm moveItemAtPath:[modsDir stringByAppendingPathComponent:file] toPath:target error:&error]) {
            NSLog(@"[JavaLauncher] Moved %@ to mods/crystall-disabled: Chromium cannot run on iOS, Crystall's stand-in is used instead", file);
        } else {
            NSLog(@"[JavaLauncher] Could not move %@ away: %@", file, error.localizedDescription);
        }
    }
    if (!usesMCEF) return;

    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[@"mcef" stringByAppendingPathComponent:standInName]];
    if (![fm fileExistsAtPath:bundled] || [fm contentsEqualAtPath:bundled andPath:installed]) return;
    [fm removeItemAtPath:installed error:nil];
    NSError *error;
    if ([fm copyItemAtPath:bundled toPath:installed error:&error]) {
        NSLog(@"[JavaLauncher] Installed Crystall's MCEF stand-in (web pages through iOS web views)");
    } else {
        NSLog(@"[JavaLauncher] Could not install the MCEF stand-in: %@", error.localizedDescription);
    }
}

// Bobby keeps the chunks one saw on a server, for the World Viewer. It leaves out the ones around the player when they
// leave, so a small mod of Crystall's (mods/crystall-servers) goes with it. It stays in the app: Fabric gets its path.
static NSString *keepsServerChunks(NSString *gameDir, NSDictionary *launchTarget) {
    NSString *mainClass = launchTarget[@"mainClass"];
    if (![mainClass isKindOfClass:NSString.class] || ![mainClass containsString:@"fabricmc"]) return nil;
    NSString *mod = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"servers/crystall-servers.jar"];
    if (![fm fileExistsAtPath:mod]) return nil;
    if ([CrystallMod pathForLaunch:launchTarget]) return mod; // Bobby is inside
    for (NSString *file in [fm contentsOfDirectoryAtPath:[gameDir stringByAppendingPathComponent:@"mods"] error:nil]) {
        NSString *lower = file.lowercaseString;
        if ([lower hasPrefix:@"bobby"] && [lower hasSuffix:@".jar"]) return mod;
    }
    return nil;
}

// A Fabric mod's own description, or nil
static NSDictionary *fabricModInfo(NSString *path) {
    UZKArchive *archive = [[UZKArchive alloc] initWithPath:path error:nil];
    NSData *data = [archive extractDataFromFile:@"fabric.mod.json" error:nil];
    id info = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [info isKindOfClass:NSDictionary.class] ? info : nil;
}

// The mods that cannot run with Crystall Metal: the ones that change the OpenGL drawing, and every mod that
// depends on one of them (Podium needs Sodium, for example). Fabric does not start with a dependency missing.
// With shaders (1.18 to 1.21.5 on the library, mods/crystall-gl) Sodium and Iris stay: the library draws their OpenGL.
// Their relatives on other mod loaders wait, they were never tried.
static NSArray<NSString *> *modsThatNeedOpenGL(NSString *modsDir, BOOL shaders) {
    NSArray<NSString *> *all = shaders ? @[@"vulkanmod", @"nvidium", @"embeddium", @"rubidium", @"oculus"]
        : @[@"sodium", @"iris", @"vulkanmod", @"nvidium", @"indium", @"embeddium", @"rubidium", @"oculus"];
    NSSet *openGLMods = [NSSet setWithArray:all];
    NSMutableDictionary<NSString *, NSSet *> *names = [NSMutableDictionary new], *needs = [NSMutableDictionary new];
    NSMutableArray<NSString *> *off = [NSMutableArray new];
    NSMutableSet *gone = openGLMods.mutableCopy;
    for (NSString *file in [fm contentsOfDirectoryAtPath:modsDir error:nil]) {
        NSString *lower = file.lowercaseString;
        if (![lower hasSuffix:@".jar"]) continue;
        NSDictionary *info = fabricModInfo([modsDir stringByAppendingPathComponent:file]);
        NSMutableSet *own = [NSMutableSet new];
        if ([info[@"id"] isKindOfClass:NSString.class]) [own addObject:info[@"id"]];
        if ([info[@"provides"] isKindOfClass:NSArray.class]) [own addObjectsFromArray:info[@"provides"]];
        BOOL byName = (!shaders && ([lower containsString:@"sodium"] || [lower hasPrefix:@"indium"] || [lower hasPrefix:@"iris"])) || [lower hasPrefix:@"oculus"]
            || [lower hasPrefix:@"embeddium"] || [lower hasPrefix:@"rubidium"] || [lower containsString:@"vulkanmod"] || [lower containsString:@"nvidium"];
        if (byName || [own intersectsSet:openGLMods]) {
            [off addObject:file];
            [gone unionSet:own];
            continue;
        }
        names[file] = own;
        needs[file] = [info[@"depends"] isKindOfClass:NSDictionary.class] ? [NSSet setWithArray:[info[@"depends"] allKeys]] : [NSSet set];
    }
    for (BOOL again = YES; again;) {
        again = NO;
        for (NSString *file in names.allKeys) {
            if (![needs[file] intersectsSet:gone]) continue;
            [off addObject:file];
            [gone unionSet:names[file]];
            [names removeObjectForKey:file];
            again = YES;
        }
    }
    return off;
}

// Crystall Metal (mods/crystall-metal) is a mod that replaces Minecraft's OpenGL drawing. It is put into the
// instance while it is chosen as the renderer. Sodium, Iris and mods for them change the OpenGL drawing
// it replaces, so they and the mods that need them wait in mods/crystall-metal-off and come back when another renderer is chosen.
//
// Minecraft 26.1 and later need no mod and no mod loader: a Java agent (mods/crystall-metal-26) puts Metal into
// Minecraft's own list of graphics backends. Returns the path of the agent when it is to be used.
//
// Everything up to 1.21.5, and 1.21.6 to 1.21.11 without Fabric, gets neither: a library takes the place of OpenGL (rendererForLaunch).
// Since 26.4 Minecraft makes its chunk buffer as large as the largest texel buffer. OpenGL ES 3.0, all that iOS has, knows
// none and answers 0: "Cannot fit allocation of size 11968 into staging buffer of size 0", as soon as a world opens
static BOOL chunksNeedTexelBuffers(NSString *version) {
    NSArray<NSString *> *numbers = [version isKindOfClass:NSString.class] ? [version componentsSeparatedByString:@"."] : @[];
    int major = numbers.count ? numbers[0].intValue : 0;
    return major > 26 || (major == 26 && numbers.count > 1 && numbers[1].intValue >= 4);
}

static NSString *useMetalMod(NSString *gameDir, NSDictionary *launchTarget) {
    static NSString *const modName = @"crystall-metal.jar";
    NSString *modsDir = [gameDir stringByAppendingPathComponent:@"mods"];
    NSString *waitingDir = [modsDir stringByAppendingPathComponent:@"crystall-metal-off"];
    NSString *installed = [modsDir stringByAppendingPathComponent:modName];
    BOOL chosen = [[PLProfiles resolveKeyForCurrentProfile:@"renderer"] isEqual:@ RENDERER_NAME_METAL];
    NSString *version = launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"];
    MetalWay way = metalWay(launchTarget);
    if (!chosen && way == MetalWayAgent && chunksNeedTexelBuffers(version) && !modsThatNeedOpenGL(modsDir, NO).count) {
        NSLog(@"[JavaLauncher] OpenGL on iOS cannot hold the chunks of Minecraft %@: Crystall Metal draws instead", version);
        chosen = YES;
    }
    if (chosen && way == MetalWayNone) {
        NSLog(@"[JavaLauncher] Crystall Metal cannot draw Minecraft %@. Using MobileGlues", version);
        chosen = NO;
    }

    // Iris on the library: tried with Fabric. What waited from before comes back
    NSArray<NSString *> *parts = [version isKindOfClass:NSString.class] ? [version componentsSeparatedByString:@"."] : @[];
    int minor = parts.count > 1 ? parts[1].intValue : 0;
    NSString *mainClass = launchTarget[@"mainClass"];
    BOOL shaders = way == MetalWayLibrary && ((minor >= 18 && minor <= 20) || (minor == 21 && (parts.count == 2 || parts[2].intValue <= 5)))
        && [mainClass isKindOfClass:NSString.class] && [mainClass containsString:@"fabricmc"];
    if (!chosen || way == MetalWayLibrary) {
        [fm removeItemAtPath:installed error:nil];
        for (NSString *file in [fm contentsOfDirectoryAtPath:waitingDir error:nil]) {
            NSString *back = [modsDir stringByAppendingPathComponent:file];
            if (![fm fileExistsAtPath:back]) [fm moveItemAtPath:[waitingDir stringByAppendingPathComponent:file] toPath:back error:nil];
        }
        if (!chosen) return nil;
    }
    for (NSString *file in modsThatNeedOpenGL(modsDir, shaders)) {
        [fm createDirectoryAtPath:waitingDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *target = [waitingDir stringByAppendingPathComponent:file];
        [fm removeItemAtPath:target error:nil];
        if ([fm moveItemAtPath:[modsDir stringByAppendingPathComponent:file] toPath:target error:nil]) {
            NSLog(@"[JavaLauncher] %@ waits in mods/crystall-metal-off while Crystall Metal draws", file);
        }
    }
    if (way == MetalWayLibrary) return nil;
    if (way == MetalWayAgent) {
        [fm removeItemAtPath:installed error:nil];
        return metalFile(@"crystall-metal-agent.jar");
    }
    NSString *bundled = metalFile(metalModFor(version));
    if ([fm contentsEqualAtPath:bundled andPath:installed]) return nil;
    [fm createDirectoryAtPath:modsDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm removeItemAtPath:installed error:nil];
    NSError *error;
    if (![fm copyItemAtPath:bundled toPath:installed error:&error]) {
        NSLog(@"[JavaLauncher] Could not install Crystall Metal: %@", error.localizedDescription);
    }
    return nil;
}

// Java 8, 17 and 25 are downloaded into Crystall's Documents (see CrystallJavaDownloader). Nothing there is signed, so
// Java itself only loads while the dyld bypass is active. The choice is the same as in launchJVM below.
static BOOL usesDownloadedJava(id launchTarget, int minVersion) {
    NSString *tag = @"execute_jar";
    if ([launchTarget isKindOfClass:NSDictionary.class]) {
        int preferred = [PLProfiles resolveKeyForCurrentProfile:@"javaVersion"].intValue;
        if (preferred > 0 && minVersion <= preferred) minVersion = preferred;
        tag = minVersion <= 8 ? @"1_16_5_older" : @"1_17_newer";
    }
    NSString *home = getSelectedJavaHome(tag, minVersion);
    return home && ![home hasPrefix:NSBundle.mainBundle.bundlePath];
}

// A JIT helper once more: Crystall's own (it waits for the old one to end first), or StikDebug where that one cannot run
// (inside LiveContainer) or is not wanted. Whether a debugger is attached afterwards
static BOOL startJITHelperAgain(void) {
    if (NSThread.isMainThread) return NO;
    __block BOOL failed = NO;
    if (CrystallBuiltInJIT.shouldUse) {
        NSLog(@"[JavaLauncher] No JIT helper is attached: starting Crystall's own");
        dispatch_async(dispatch_get_main_queue(), ^{
            [CrystallBuiltInJIT enableJITOrElse:^(NSString *reason) {
                NSLog(@"[JavaLauncher] The JIT helper did not start: %@", reason);
                failed = YES;
            }];
        });
    } else {
        NSLog(@"[JavaLauncher] No JIT helper is attached: asking StikDebug again");
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:CrystallBuiltInJIT.stikDebugURL options:@{} completionHandler:^(BOOL opened) {
                if (opened) return;
                NSLog(@"[JavaLauncher] StikDebug could not be opened");
                failed = YES;
            }];
        });
    }
    for (int i = 0; i < 600 && !failed && !JIT26IsLikelyDebuggerKeepAttached(); i++) usleep(100 * 1000);
    if (!JIT26IsLikelyDebuggerKeepAttached()) return NO;
    NSLog(@"[JavaLauncher] The JIT helper is there");
    sleep(1); // its script gets ready
    return YES;
}

// Whether the attached debugger runs the script Java needs
static BOOL debuggerHasOurScript(void) {
    // Once it has the extension (below), the same question asks for memory instead: a second start must not take that
    // answer for another script. A debugger that is attached is the parent process
    static pid_t ours;
    if (ours && ours == getppid()) return YES;
    void *answer = JIT26CreateRegionLegacy(getpagesize());
    if ((uint32_t)(uintptr_t)answer == 0x690000E0) {
        ours = getppid();
        return YES;
    }
    NSLog(@"[JavaLauncher] The attached debugger has another JIT script (answer %p)", answer);
    munmap(answer, getpagesize());
    return NO;
}

int launchJVM(NSString *username, id launchTarget, int width, int height, int minVersion) {
    NSLog(@"[JavaLauncher] Beginning JVM launch");

    init_loadDefaultEnv();
    init_loadCustomEnv();

    DeviceGetJITFlags(YES); // refresh JIT flags right after loading env
    // No JIT (Settings > Debug): Java 21's Zero VM. Nothing below may ask a debugger for anything (no one answers)
    NSString *noJITHome = isJITEnabled(false) ? nil : CrystallBuiltInJIT.noJITJavaHome;
    BOOL requiresTXMWorkaround = !noJITHome && DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM);
    BOOL jit26AlwaysAttached = getPrefBool(@"debug.debug_always_attached_jit");
    if (requiresTXMWorkaround && !jit26AlwaysAttached && instanceHasMods(launchTarget)) {
        NSLog(@"[JavaLauncher] This instance has mods: staying attached to StikDebug so that their native libraries can load.");
        jit26AlwaysAttached = YES;
    }
    if (requiresTXMWorkaround && !jit26AlwaysAttached && versionNeedsNewerJNA(launchTarget)) {
        NSLog(@"[JavaLauncher] This Minecraft version needs a newer JNA than Crystall's iOS build: staying attached to StikDebug so that its native library can load.");
        jit26AlwaysAttached = YES;
    }
    if (requiresTXMWorkaround && !jit26AlwaysAttached && usesDownloadedJava(launchTarget, minVersion)) {
        NSLog(@"[JavaLauncher] This Java was downloaded: staying attached to StikDebug so that it can load.");
        jit26AlwaysAttached = YES;
    }
    // The next step asks the debugger. CS_DEBUGGED stays set after it let go (a JIT helper that iOS stopped), and then
    // the question would close Crystall without a word
    for (int i = 0; requiresTXMWorkaround && i < 30 && !JIT26IsLikelyDebuggerKeepAttached(); i++) usleep(100 * 1000);
    if (requiresTXMWorkaround && !JIT26IsLikelyDebuggerKeepAttached()) startJITHelperAgain();
    if (requiresTXMWorkaround && !JIT26IsLikelyDebuggerKeepAttached()) {
        NSLog(@"[JavaLauncher] JIT was on, but the debugger is gone: not starting Java");
        UIKit_returnToSplitView();
        showDialog(localize(@"Error", nil), localize(getenv("LC_HOME_PATH") ? @"crystall.jit.gone.container" : @"crystall.jit.gone", nil));
        [PLLogOutputView handleExitCode:1];
        return 1;
    }
    if (requiresTXMWorkaround) {
        BOOL ourScript = debuggerHasOurScript();
        if (!ourScript) {
            // Another app switched JIT on, with an old script. That one lets go after a single question, and then
            // Crystall's own helper can do it properly
            for (int i = 0; i < 50 && JIT26IsLikelyDebuggerKeepAttached(); i++) usleep(100 * 1000);
            ourScript = !JIT26IsLikelyDebuggerKeepAttached() && startJITHelperAgain() && debuggerHasOurScript();
        }
        if (!ourScript) {
            NSString *inBundleScriptPath = [NSBundle.mainBundle pathForResource:@"UniversalJIT26" ofType:@"js"];
            NSString *lcAppInfoPath = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"LCAppInfo.plist"];
            NSMutableDictionary *lcAppInfo = [NSMutableDictionary dictionaryWithContentsOfFile:lcAppInfoPath];
            if(lcAppInfo) {
                // if this is inside LiveContainer, we assign script ourselves and prompt user to restart Crystall
                lcAppInfo[@"jitLaunchScriptJs"] = [[NSData dataWithContentsOfFile:inBundleScriptPath] base64EncodedStringWithOptions:0];
                if([lcAppInfo writeToFile:lcAppInfoPath atomically:YES]) {
                    showDialog(localize(@"Error", nil), @"Crystall was launched with a legacy script. We have updated the script to Universal, please restart LiveContainer to continue.");
                    [PLLogOutputView handleExitCode:1];
                    return 1;
                }
            }
            [NSFileManager.defaultManager copyItemAtPath:inBundleScriptPath toPath:[NSString stringWithFormat:@"%s/UniversalJIT26.js", getenv("AME_HOME")] error:nil];
            UIKit_returnToSplitView();
            showDialog(localize(@"Error", nil), localize(@"crystall.jit.other_script", nil));
            [PLLogOutputView handleExitCode:1];
            return 1;
        }
        JIT26SendJITScript([NSString stringWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"UniversalJIT26Extension" ofType:@"js"]]);
        JIT26SetDetachAfterFirstBr(!jit26AlwaysAttached);
        // make sure we don't get stuck in EXC_BAD_ACCESS
        task_set_exception_ports(mach_task_self(), EXC_MASK_BAD_ACCESS, 0, EXCEPTION_DEFAULT, MACHINE_THREAD_STATE);
    }
    if (noJITHome) {
        NSLog(@"[JavaLauncher] No JIT: unsigned libraries (some mods' natives) can't load");
    } else if (!requiresTXMWorkaround || jit26AlwaysAttached) {
        if (jit26AlwaysAttached) {
            // Only allow StikDebug to catch our breakpoints to prevent any stutters
            task_set_exception_ports(mach_task_self(), EXC_MASK_ALL & ~EXC_MASK_BREAKPOINT, 0,
                EXCEPTION_DEFAULT, THREAD_STATE_NONE);
        }
        // Activate Library Validation bypass for external runtime and dylibs (JNA, etc)
        init_bypassDyldLibValidation();
    } else {
        NSLog(@"[DyldLVBypass] Hook disabled! Loading unsigned dylib will cause code signature error. Turn on \"Keep attached to StikDebug\" in the debug settings if a mod needs one.");
    }

    BOOL launchJar = NO;
    NSString *metalAgent, *benchmark, *serverMod, *crystallMod;
    NSString *gameDir;
    NSString *defaultJRETag;
    NSCAssert(launchTarget, @"Unexpected nil launchTarget");
    if ([launchTarget isKindOfClass:NSDictionary.class]) {
        // Get preferred Java version from current profile
        int preferredJavaVersion = [PLProfiles resolveKeyForCurrentProfile:@"javaVersion"].intValue;
        if (preferredJavaVersion > 0) {
            if (minVersion > preferredJavaVersion) {
                NSLog(@"[JavaLauncher] Profile's preferred Java version (%d) does not meet the minimum version (%d), dropping request", preferredJavaVersion, minVersion);
            } else {
                NSDebugLog(@"[PLProfiles] Applying javaVersion");
                minVersion = preferredJavaVersion;
            }
        }
        if (minVersion <= 8) {
            defaultJRETag = @"1_16_5_older";
        } else {
            defaultJRETag = @"1_17_newer";
        }

        // Setup RENDERER
        NSString *profileRenderer = [PLProfiles resolveKeyForCurrentProfile:@"renderer"];
        NSString *renderer = rendererForLaunch(launchTarget);
        if ([renderer isEqualToString:@ RENDERER_NAME_CRYSTALL_GL]) {
            NSLog(@"[JavaLauncher] Crystall Metal draws this version's OpenGL");
            if (drawsTheOldWay(launchTarget)) setenv("CRYSTALL_GL_OLD", "1", 1);
            else unsetenv("CRYSTALL_GL_OLD");
            // Crystall's own shader for these (mods/crystall-gl/native/look.inc), switched on in the profile
            if (drawsTheOldWay(launchTarget) && [[PLProfiles resolveKeyForCurrentProfile:@"crystallShader"] isEqual:@"on"]) {
                NSString *version = launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"];
                NSArray<NSString *> *numbers = [version componentsSeparatedByString:@"."];
                // Where the water is in the one picture of all blocks: before 1.5, and elsewhere in Classic
                BOOL classic = [version hasPrefix:@"rd-"] || [version hasPrefix:@"c0."];
                BOOL fixed = isBeforeRelease(version) || (numbers.count > 1 && numbers[1].intValue < 5);
                setenv("CRYSTALL_GL_LOOK", "1", 1);
                setenv("CRYSTALL_GL_ATLAS", classic ? "2" : fixed ? "1" : "0", 1);
                NSLog(@"[JavaLauncher] With the Crystall shader");
            } else {
                unsetenv("CRYSTALL_GL_LOOK");
            }
        } else if ([profileRenderer isEqualToString:@ RENDERER_NAME_METAL]) {
            NSLog(@"[JavaLauncher] Crystall Metal is chosen, MobileGlues stands by");
        } else if (profileRenderer && ![renderer isEqualToString:profileRenderer]) {
            NSLog(@"[JavaLauncher] %@ cannot run the shaders of this version, using MobileGlues", profileRenderer);
        }
        NSLog(@"[JavaLauncher] RENDERER is set to %@\n", renderer);
        setenv("RENDERER", renderer.UTF8String, 1);
        // Setup gameDir
        gameDir = [NSString stringWithFormat:@"%s/instances/%@/%@",
            getenv("AME_HOME"), getPrefObject(@"general.game_directory"),
            [PLProfiles resolveKeyForCurrentProfile:@"gameDir"]]
            .stringByStandardizingPath;
        if (!BaseAuthenticator.mayPlay) {
            NSLog(@"[JavaLauncher] This account does not own Minecraft");
            UIKit_returnToSplitView();
            showDialog(localize(@"Error", nil), localize(@"login.needs_minecraft", nil));
            return 1;
        }
        // A modpack whose install did not finish (ModpackUtils' marker): with mods missing it would only stop in
        // Fabric's or Forge's error, so say what is wrong instead
        if ([NSFileManager.defaultManager fileExistsAtPath:[gameDir stringByAppendingPathComponent:@".crystall-pack-incomplete"]]) {
            NSLog(@"[JavaLauncher] This modpack did not finish installing");
            UIKit_returnToSplitView();
            showDialog(localize(@"Error", nil), localize(@"crystall.pack.incomplete", nil));
            return 1;
        }
        replaceMCEFForIOS(gameDir, launchTarget);
        metalAgent = useMetalMod(gameDir, launchTarget);
        benchmark = [CrystallBenchmark prepareLaunchIn:gameDir];
        disableForgeEarlyWindow(gameDir, launchTarget);
        quietVoiceChat(gameDir);
        [CrystallCloud gameStarts];
        serverMod = keepsServerChunks(gameDir, launchTarget);
        crystallMod = [CrystallMod pathForLaunch:launchTarget];
        // 1.14 to 1.19 would join a server before the game has loaded (crystall_join.h)
        NSString *joining = launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"];
        int minor = [joining isKindOfClass:NSString.class] && [joining hasPrefix:@"1."] ? [joining substringFromIndex:2].intValue : 0;
        if (getenv("CRYSTALL_QUICKPLAY_SERVER") && minor >= 14 && minor <= 19) setenv("CRYSTALL_JOIN_WAIT", "1", 1);
        else unsetenv("CRYSTALL_JOIN_WAIT");
    } else {
        defaultJRETag = @"execute_jar";
        gameDir = @(getenv("GAME_DIR"));
        launchJar = YES;
    }
    NSLog(@"[JavaLauncher] Looking for Java %d or later", minVersion);
    NSString *javaHome = getSelectedJavaHome(defaultJRETag, minVersion);
    // No JIT: Java 21 with its Zero VM, for every version that runs on Java 21
    if (noJITHome) {
        if (minVersion > 21 || minVersion < 16) {
            UIKit_returnToSplitView();
            showDialog(localize(@"Error", nil), [NSString stringWithFormat:localize(@"crystall.nojit.unsupported", nil), minVersion]);
            return 1;
        }
        javaHome = noJITHome;
        NSLog(@"[JavaLauncher] No JIT: Java 21's Zero VM");
    }

    if (javaHome == nil) {
        UIKit_returnToSplitView();
        BOOL isExecuteJar = [defaultJRETag isEqualToString:@"execute_jar"];
        showDialog(localize(@"Error", nil), [NSString stringWithFormat:localize(@"java.error.missing_runtime", nil),
            isExecuteJar ? [launchTarget lastPathComponent] : PLProfiles.current.selectedProfile[@"lastVersionId"], minVersion]);
        return 1;
    } else if ([javaHome hasPrefix:@(getenv("AME_HOME"))]) {
        // Copy libawt_xawt.dylib
        NSString *dest = [NSString stringWithFormat:@"%@/lib/libawt_xawt.dylib", javaHome];
        NSString *source = [NSString stringWithFormat:@"%@/Frameworks/libawt_xawt.dylib", NSBundle.mainBundle.bundlePath];
        NSError *error;
        [fm removeItemAtPath:dest error:nil];
        [fm copyItemAtPath:source toPath:dest error:&error];
        if (error) {
            NSLog(@"[JavaLauncher] Copy libawt_xawt.dylib failed: %@", error.localizedDescription);
        }
    }

    setenv("JAVA_HOME", javaHome.UTF8String, 1);
    NSLog(@"[JavaLauncher] JAVA_HOME has been set to %@", javaHome);

    extern void CrystallHearGameSound(void); // crystall_audio.m
    CrystallHearGameSound();

    int allocmem;
    if (getPrefBool(@"java.auto_ram")) {
        CGFloat autoRatio = getEntitlementValue(@"com.apple.private.memorystatus") ? 0.4 : 0.25;
        allocmem = roundf((NSProcessInfo.processInfo.physicalMemory >> 20) * autoRatio);
    } else {
        allocmem = getPrefInt(@"java.allocated_memory");
    }
    NSLog(@"[JavaLauncher] Max RAM allocation is set to %d MB", allocmem);
    // iPadOS closes an app that goes over its memory limit, without any error. Besides the Java heap,
    // the game needs memory for the renderer, textures and Java itself: keep about 1 GB free for
    // that, so a memory setting that is too high does not end the game in the middle of playing.
    size_t availableBytes = os_proc_available_memory();
    if (availableBytes > 0) {
        int availableMB = (int)(availableBytes >> 20);
        int heapLimit = availableMB - 1024;
        NSLog(@"[JavaLauncher] iPadOS allows Crystall %d MB more memory", availableMB);
        if (allocmem > heapLimit) {
            int lowered = MAX(heapLimit, MIN(allocmem, 1024));
            if (lowered < allocmem) {
                NSLog(@"[JavaLauncher] Lowered the RAM allocation from %d MB to %d MB, so that iPadOS does not close the game for using too much memory", allocmem, lowered);
                allocmem = lowered;
            }
        }
    }
    // Without the extended virtual addressing entitlement, iPadOS gives the app a small address
    // space, and Java reserves the whole heap in it up front. Native code (the renderer, SDL, the
    // shader compilers of Minecraft 26.x, textures) then finds no room left and the game ends at once
    // with std::bad_alloc. Leave 2.5 GB of address space for it.
    if (!getEntitlementValue(@"com.apple.developer.kernel.extended-virtual-addressing")) {
        int freeMB = freeAddressSpaceMB();
        int nativeMB = 2560;
        NSLog(@"[JavaLauncher] Free address space: %d MB (no extended virtual addressing)", freeMB);
        if (freeMB > 0 && allocmem > freeMB - nativeMB) {
            int lowered = MAX(1024, freeMB - nativeMB);
            if (lowered < allocmem) {
                NSLog(@"[JavaLauncher] Lowered the RAM allocation from %d MB to %d MB, to leave room for the renderer and native libraries", allocmem, lowered);
                allocmem = lowered;
            }
        }
    }
    // An installer (Forge's, or a mod's) is not the game: it gets at most 2 GB. Given Minecraft's whole heap,
    // Forge's installer left too little address space and died when Java's compiler asked for 128 MB
    // ("insufficient memory ... Chunk::new").
    if (launchJar && allocmem > 2048) {
        NSLog(@"[JavaLauncher] Installer: lowered the RAM allocation from %d MB to 2048 MB", allocmem);
        allocmem = 2048;
    }
    if (!validateVirtualMemorySpace(allocmem)) {
        UIKit_returnToSplitView();
        if (getEntitlementValue(@"com.apple.developer.kernel.increased-memory-limit")) {
            showDialog(localize(@"Error", nil), @"Insufficient contiguous virtual memory space. Lower memory allocation and try again.");
        } else {
            showDialog(localize(@"Error", nil), @"Insufficient contiguous virtual memory space. Increased Memory Limit entitlement is missing, please add it via GetMoreRam app.");
        }
        return 1;
    }

    // Setup options.txt
    [MinecraftOptionUtils setupOptionsAtGameDir:gameDir];
    if (noJITHome && !launchJar) [MinecraftOptionUtils applyNoJITLimits];
    
    int margc = -1;
    const char *margv[1000];

    margv[++margc] = [NSString stringWithFormat:@"%@/bin/java", javaHome].UTF8String;
    if (noJITHome) {
        // Java 21's Zero VM (lib/zero, listed in lib/jvm.cfg): an interpreter that makes no machine code, so no JIT
        margv[++margc] = "-zero";
        // Flags only the JIT compilers know (from profiles or Crystall) must not stop it from starting
        margv[++margc] = "-XX:+IgnoreUnrecognizedVMOptions";
    }
    margv[++margc] = "-XstartOnFirstThread";
    if (!launchJar) {
        margv[++margc] = "-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader";
    } else {
        // An installer runs for minutes, not hours: the quick compiler is enough, and the optimizing one (C2) is
        // what asked for 128 MB at once and ended Forge's installer
        margv[++margc] = "-XX:TieredStopAtLevel=1";
    }
    // Start with a quarter of the heap (128 to 512 MB): with 128 MB, Java spent the first seconds of
    // the game start collecting garbage and growing the heap step by step
    int initialHeap = MAX(128, MIN(512, allocmem / 4));
    margv[++margc] = [NSString stringWithFormat:@"-Xms%dM", initialHeap].UTF8String;
    margv[++margc] = [NSString stringWithFormat:@"-Xmx%dM", allocmem].UTF8String;
    // Petey Client draws PC style ImGui panels whenever ImGui loads, and its touch friendly menu only
    // where ImGui fails (as on Amethyst). Crystall ships a working ImGui, so ask for the plain menu.
    margv[++margc] = "-Dpetey.plainmenu=true";
    // Forge 1.17 to 1.19 read their early progress window switch from here (newer ones from config/fml.toml)
    margv[++margc] = "-Dfml.earlyprogresswindow=false";
    margv[++margc] = [NSString stringWithFormat:@"-Djava.library.path=%@/Frameworks", NSBundle.mainBundle.bundlePath].UTF8String;
    // Mods with imgui-java (Anubis, ...) would unpack their unsigned macOS library, which only loads
    // while StikDebug stays attached: point them at Crystall's signed iOS build instead
    NSString *imguiLibrary = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/libimgui-java64.dylib"];
    if ([NSFileManager.defaultManager fileExistsAtPath:imguiLibrary]) {
        margv[++margc] = [NSString stringWithFormat:@"-Dimgui.library.path=%@/Frameworks", NSBundle.mainBundle.bundlePath].UTF8String;
    }
    margv[++margc] = [NSString stringWithFormat:@"-Duser.dir=%@", gameDir].UTF8String;
    margv[++margc] = [NSString stringWithFormat:@"-Duser.home=%s", getenv("AME_HOME")].UTF8String;
    margv[++margc] = [NSString stringWithFormat:@"-Duser.timezone=%@", NSTimeZone.localTimeZone.name].UTF8String;
    // In these languages Java writes numbers with digits of their own. Shaders and many mods cannot read those
    if ([@[@"ar", @"fa", @"ur", @"ps", @"ckb", @"bn", @"mr", @"ne", @"my"] containsObject:[NSLocale.preferredLanguages.firstObject componentsSeparatedByString:@"-"].firstObject ?: @""]) {
        margv[++margc] = "-Duser.language=en";
        margv[++margc] = "-Duser.country=US";
    }
    margv[++margc] = [NSString stringWithFormat:@"-DUIScreen.maximumFramesPerSecond=%d", (int)UIScreen.mainScreen.maximumFramesPerSecond].UTF8String;
    margv[++margc] = "-Dorg.lwjgl.glfw.checkThread0=false";
    NSMutableArray<NSString *> *added = [NSMutableArray new];
    if (serverMod) [added addObject:serverMod];
    if (crystallMod) {
        [added addObject:crystallMod];
        margv[++margc] = "-Dcrystall.app=ios"; // the mod may ask, see CrystallModLink
    }
    if (added.count) margv[++margc] = [NSString stringWithFormat:@"-Dfabric.addMods=%@", [added componentsJoinedByString:@":"]].UTF8String;
    // Crystall's mod always brings Crystall Metal along: it only draws when it is the chosen renderer
    if (crystallMod && ![[PLProfiles resolveKeyForCurrentProfile:@"renderer"] isEqual:@ RENDERER_NAME_METAL]) margv[++margc] = "-Dcrystall.metal.lib=off";
    // Infdev, Alpha and Beta sort what they draw in a way that Java 7 and newer may stop the game for
    id played = [launchTarget isKindOfClass:NSDictionary.class] ? launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"] : nil;
    if ([played isKindOfClass:NSString.class] && isBeforeRelease(played)) margv[++margc] = "-Djava.util.Arrays.useLegacyMergeSort=true";
    margv[++margc] = "-Dorg.lwjgl.system.allocator=system";
    //margv[++margc] = "-Dorg.lwjgl.util.NoChecks=true";
    margv[++margc] = "-Dlog4j2.formatMsgNoLookups=true";
    // Minecraft 1.21.11 and newer bring a network library for macOS (netty's kqueue). It ends the game on iOS as soon
    // as a server is asked; Java's own network code does the same job, as it did in all older versions
    margv[++margc] = "-Dio.netty.transport.noNative=true";
    // Sodium checks that LWJGL is exactly the version it was built against and stops the game
    // otherwise. Crystall runs its own LWJGL 3.3.3 build for iOS, so switch that check off;
    // together with the POJAV_RENDERER cleanup above, Sodium no longer needs the Podium mod.
    margv[++margc] = "-Dsodium.checks.issue2561=false";
    // The iOS JDK has no Java Sound device. Crystall brings one (crystall_audio.m);
    // make it the default so mods that play music through Java Sound get sound.
    margv[++margc] = "-Djavax.sound.sampled.SourceDataLine=org.crystall.sound.CrystallMixerProvider";

    // Preset OpenGL libname
    const char *glLibName = getenv("RENDERER");
    if (glLibName) {
        if (!strcmp(glLibName, "auto")) {
            // workaround only applies to 1.20.2+
            glLibName = RENDERER_NAME_MTL_ANGLE;
        }
        margv[++margc] = [NSString stringWithFormat:@"-Dorg.lwjgl.opengl.libname=%s", glLibName].UTF8String;
    }

    NSString *librariesPath = [NSString stringWithFormat:@"%@/libs", NSBundle.mainBundle.bundlePath];
    margv[++margc] = [NSString stringWithFormat:@"-javaagent:%@/patchjna_agent.jar=", librariesPath].UTF8String;
    if (benchmark) margv[++margc] = [NSString stringWithFormat:@"-Dcrystall.benchmark=%@", benchmark].UTF8String;
    if (metalAgent) {
        margv[++margc] = [NSString stringWithFormat:@"-javaagent:%@", metalAgent].UTF8String;
    }
    if(getPrefBool(@"general.cosmetica")) {
        margv[++margc] = [NSString stringWithFormat:@"-javaagent:%@/arc_dns_injector.jar=23.95.137.176", librariesPath].UTF8String;
    }

    // Workaround random stack guard allocation crashes
    margv[++margc] = "-XX:+UnlockExperimentalVMOptions";
    margv[++margc] = "-XX:+DisablePrimordialThreadGuardPages";

    // On iOS 26, use mirror mapped JIT by default
    // Java 8's G1 does not know that mapping: it writes moved references straight into compiled code, which is read-only
    // there, and the first collection ends Java with SIGBUS in G1ParCopyClosure (oopDesc::encode_store_heap_oop was not
    // adapted; the other collectors use encode_store_heap_oop_not_null, which was). Newer Java versions are fine.
    BOOL java8Mirrored = NO;
    if (@available(iOS 26.0, *)) {
        if (!noJITHome) {
            margv[++margc] = "-XX:+MirrorMappedCodeCache";
            java8Mirrored = [fm fileExistsAtPath:[javaHome stringByAppendingPathComponent:@"lib/jli/libjli.dylib"]];
        }
    }

    // Java 8's optimizing compiler can ask for 128 MB at once under that mapping, which ends the game. Where that
    // happened (CrystallCrashHelp keeps it), only the quick compiler works from then on
    if (java8Mirrored && !launchJar && getPrefBool(@"internal.java8_quick")) {
        NSLog(@"[JavaLauncher] Java 8 uses its quick compiler only");
        margv[++margc] = "-XX:TieredStopAtLevel=1";
    }

    // Garbage collector settings of Mojang's own launcher: G1 with short pauses and large
    // regions, so the game stutters less while it allocates (big texture and chunk arrays
    // stay out of G1's slow "humongous" path). Skipped when the profile's custom JVM flags
    // pick a collector themselves, since a second collector would stop the JVM from starting.
    NSString *customJvmArgs = [PLProfiles resolveKeyForCurrentProfile:@"javaArgs"];
    if (java8Mirrored && [customJvmArgs isKindOfClass:NSString.class]) {
        customJvmArgs = [customJvmArgs stringByReplacingOccurrencesOfString:@"-XX:+UseG1GC" withString:@""];
    }
    if (![customJvmArgs isKindOfClass:NSString.class] ||
        [customJvmArgs rangeOfString:@"-XX:\\+Use[A-Za-z0-9]*GC\\b" options:NSRegularExpressionSearch].location == NSNotFound) {
      if (java8Mirrored) {
        // An installer needs no threads for its small heap
        margv[++margc] = launchJar ? "-XX:+UseSerialGC" : "-XX:+UseParallelGC";
      } else if (noJITHome) {
        // Interpreted, every reference store runs the collector's write barrier in C++: Parallel's is a single
        // card mark, G1's several steps
        margv[++margc] = "-XX:+UseParallelGC";
      } else {
        margv[++margc] = "-XX:+UseG1GC";
        margv[++margc] = "-XX:G1NewSizePercent=20";
        margv[++margc] = "-XX:G1ReservePercent=20";
        margv[++margc] = "-XX:MaxGCPauseMillis=50";
        margv[++margc] = "-XX:G1HeapRegionSize=32M";
      }
    }
    // No hsperfdata file: only tools like jstat read it, which do not exist on iOS, and
    // the JVM would otherwise keep a file-backed mapping in tmp that it writes to all the time.
    margv[++margc] = "-XX:-UsePerfData";

    // Disable Forge 1.16.x early progress window
    margv[++margc] = "-Dfml.earlyprogresswindow=false";

    // Load java
    NSString *libjlipath8 = [NSString stringWithFormat:@"%@/lib/jli/libjli.dylib", javaHome]; // java 8
    NSString *libjlipath11 = [NSString stringWithFormat:@"%@/lib/libjli.dylib", javaHome]; // java 11+
    BOOL isJava8 = [fm fileExistsAtPath:libjlipath8];
    setenv("INTERNAL_JLI_PATH", (isJava8 ? libjlipath8 : libjlipath11).UTF8String, 1);
    void* libjli = dlopen(getenv("INTERNAL_JLI_PATH"), RTLD_GLOBAL);

    if (!libjli) {
        const char *error = dlerror();
        NSLog(@"[Init] JLI lib = NULL: %s", error);
        UIKit_returnToSplitView();
        showDialog(localize(@"Error", nil), @(error));
        return 1;
    }

    // Setup Caciocavallo
    margv[++margc] = "-Djava.awt.headless=false";
    margv[++margc] = "-Dcacio.font.fontmanager=sun.awt.X11FontManager";
    margv[++margc] = "-Dcacio.font.fontscaler=sun.font.FreetypeFontScaler";
    margv[++margc] = [NSString stringWithFormat:@"-Dcacio.managed.screensize=%dx%d", width, height].UTF8String;
    margv[++margc] = "-Dswing.defaultlaf=javax.swing.plaf.metal.MetalLookAndFeel";
    if (isJava8) {
        // Setup Caciocavallo
        margv[++margc] = "-Dawt.toolkit=net.java.openjdk.cacio.ctc.CTCToolkit";
        margv[++margc] = "-Djava.awt.graphicsenv=net.java.openjdk.cacio.ctc.CTCGraphicsEnvironment";
    } else {
        // Required by Cosmetica to inject DNS
        margv[++margc] = "--add-opens=java.base/java.net=ALL-UNNAMED";

        // Setup Caciocavallo
        margv[++margc] = "-Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit";
        margv[++margc] = "-Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment";

        // Required by Caciocavallo17 to access internal API
        margv[++margc] = "--add-exports=java.desktop/java.awt=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/java.awt.peer=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.image=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.java2d=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/java.awt.dnd.peer=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.event=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.datatransfer=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.font=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.base/sun.security.action=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.base/java.util=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/java.awt=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/sun.font=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/sun.java2d=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.base/java.lang.reflect=ALL-UNNAMED";

        // TODO: workaround, will be removed once the startup part works without PLaunchApp
        margv[++margc] = "--add-exports=cpw.mods.bootstraplauncher/cpw.mods.bootstraplauncher=ALL-UNNAMED";
    }

    // Add Caciocavallo bootclasspath
    NSString *cacio_classpath = [NSString stringWithFormat:@"-Xbootclasspath/%s", isJava8 ? "p" : "a"];
    NSString *cacio_libs_path = [NSString stringWithFormat:@"%@/libs_caciocavallo%s", NSBundle.mainBundle.bundlePath, isJava8 ? "" : "17"];
    NSArray *files = [fm contentsOfDirectoryAtPath:cacio_libs_path error:nil];
    for(NSString *file in files) {
        if ([file hasSuffix:@".jar"]) {
            cacio_classpath = [NSString stringWithFormat:@"%@:%@/%@", cacio_classpath, cacio_libs_path, file];
        }
    }
    margv[++margc] = cacio_classpath.UTF8String;

    // FIXME: the JVM arg is deprecated; and it is currently broken for Java 25
    if (!getenv("JVM_KEEP_UseCompressedClassPointers") || !getEntitlementValue(@"com.apple.developer.kernel.extended-virtual-addressing")) {
        // In jailed environment, where extended virtual addressing entitlement isn't
        // present (for free dev account), allocating compressed space fails.
        // FIXME: does extended VA allow allocating compressed class space?
        margv[++margc] = "-XX:-UseCompressedClassPointers";
    }

    if ([launchTarget isKindOfClass:NSDictionary.class]) {
        for (NSString *arg in launchTarget[@"arguments"][@"jvm_processed"]) {
            margv[++margc] = arg.UTF8String;
        }
    }

    init_loadCustomJvmFlags(&margc, (const char **)margv, java8Mirrored);
    NSLog(@"[Init] Found JLI lib");

    NSString *classpath = [NSString stringWithFormat:@"%@/*", librariesPath];
    if (launchJar) {
        classpath = [classpath stringByAppendingFormat:@":%@", launchTarget];
    }
    // Cleanroom 0.7 and newer bring LWJGL 2's classes themselves, Crystall's own of the same name would win
    NSString *versionId = [launchTarget isKindOfClass:NSDictionary.class] ? launchTarget[@"id"] : nil;
    NSRange cleanroom = versionId ? [versionId rangeOfString:@"Cleanroom-"] : NSMakeRange(NSNotFound, 0);
    if (versionId && cleanroom.location != NSNotFound &&
            [[versionId substringFromIndex:NSMaxRange(cleanroom)] compare:@"0.7" options:NSNumericSearch] != NSOrderedAscending) {
        NSMutableArray *jars = [NSMutableArray arrayWithObject:[librariesPath stringByAppendingPathComponent:@"lwjgl-cleanroom.zip"]];
        for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:librariesPath error:nil]) {
            if ([file.pathExtension isEqualToString:@"jar"] && ![file isEqualToString:@"lwjgl.jar"]) {
                [jars addObject:[librariesPath stringByAppendingPathComponent:file]];
            }
        }
        classpath = [jars componentsJoinedByString:@":"];
    }
    margv[++margc] = "-cp";
    margv[++margc] = classpath.UTF8String;
    margv[++margc] = "net.kdt.pojavlaunch.PojavLauncher";

    if (launchJar) {
        margv[++margc] = "-jar";
    } else {
        margv[++margc] = username.UTF8String;
    }

    if ([launchTarget isKindOfClass:NSDictionary.class]) {
        margv[++margc] = [launchTarget[@"id"] UTF8String];
    } else {
        margv[++margc] = [launchTarget UTF8String];
    }
    //margv[++margc] = "ghidra.GhidraRun";

    pJLI_Launch = (JLI_Launch_func *)dlsym(libjli, "JLI_Launch");

    if (NULL == pJLI_Launch) {
        NSLog(@"[Init] JLI_Launch = NULL");
        return -2;
    }

    NSLog(@"[Init] Calling JLI_Launch");

    // Cr4shed known issue: exit after crash dump,
    // reset signal handler so that JVM can catch them
    signal(SIGSEGV, SIG_DFL);
    signal(SIGPIPE, SIG_DFL);
    signal(SIGBUS, SIG_DFL);
    signal(SIGILL, SIG_DFL);
    signal(SIGFPE, SIG_DFL);
    signal(SIGABRT, logAbort);

    // Free split VC
    tmpRootVC = nil;

    int code = pJLI_Launch(++margc, margv,
                   0, NULL, // sizeof(const_jargs) / sizeof(char *), const_jargs,
                   0, NULL, // sizeof(const_appclasspath) / sizeof(char *), const_appclasspath,
                   // These values are ignored in Java 17, so keep it anyways
                   "1.8.0-internal",
                   "1.8",

                   "java", "openjdk",
                   /* (const_jargs != NULL) ? JNI_TRUE : */ JNI_FALSE,
                   JNI_TRUE, JNI_FALSE, JNI_TRUE);
    // A game that ended without System.exit: leave as if it had, not with a black screen
    if ([launchTarget isKindOfClass:NSDictionary.class]) {
        NSLog(@"[JavaLauncher] Java has ended with %d", code);
        exit(code);
    }
    return code;
}
