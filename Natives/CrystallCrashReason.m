#import "CrystallCrashReason.h"

@implementation CrystallCrashReason

static NSArray<NSArray<NSString *> *> *All(NSString *pattern, NSString *text) {
    NSRegularExpression *search = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionAnchorsMatchLines error:nil];
    NSMutableArray *all = [NSMutableArray new];
    for (NSTextCheckingResult *one in [search matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSMutableArray *groups = [NSMutableArray new];
        for (NSUInteger i = 1; i < one.numberOfRanges; i++) {
            NSRange range = [one rangeAtIndex:i];
            [groups addObject:range.location == NSNotFound ? @"" : [text substringWithRange:range]];
        }
        [all addObject:groups];
    }
    return all;
}

// Parts of the game itself: getting or switching them off is no answer
static BOOL Game(NSString *mod) {
    return [@[@"minecraft", @"java", @"fabricloader", @"fabric-loader", @"quilt_loader", @"forge", @"neoforge", @"mixinextras"] containsObject:mod];
}

static void Add(NSMutableArray<NSString *> *list, NSString *one) { if (one.length && ![list containsObject:one]) [list addObject:one]; }

+ (instancetype)kind:(NSString *)kind names:(NSArray *)names {
    CrystallCrashReason *reason = [self new];
    reason.kind = kind;
    reason.names = names;
    reason.missing = reason.replace = reason.off = @[];
    return reason;
}

+ (instancetype)in:(NSString *)log {
    if (log.length > 3 << 20) log = [log substringFromIndex:log.length - (3 << 20)];

    // Fabric and Quilt: "Mod 'Mod Menu' (modmenu) 17.0.0 requires version 0.140 or later of mod 'Fabric API' (fabric-api), which is missing!"
    NSMutableArray *missing = [NSMutableArray new], *replace = [NSMutableArray new], *names = [NSMutableArray new], *wrong = [NSMutableArray new], *wrongNames = [NSMutableArray new];
    for (NSArray<NSString *> *one in All(@"Mod '([^'\\n]+)' \\(([\\w-]+)\\) \\S+ (?:requires|depends on) [^\\n]*? of (?:mod )?(?:'([^'\\n]*)' \\()?([\\w-]+)\\)?, (which is missing|but only the wrong versions? (?:is|are) present)", log)) {
        BOOL gone = [one[4] hasPrefix:@"which"];
        if (Game(one[3])) {
            // Made for another Minecraft
            Add(wrong, one[1]);
            Add(wrongNames, one[0]);
        } else {
            Add(gone ? missing : replace, one[3]);
            Add(names, one[2].length ? one[2] : one[3]);
        }
    }
    // Forge and NeoForge: "Mod ID: 'geckolib', Requested by: 'x', Expected range: '[4,)', Actual version: '[MISSING]'"
    for (NSArray<NSString *> *one in All(@"Mod ID: '([\\w-]+)', Requested by: '([\\w-]+)', Expected range: '[^'\\n]*', Actual version: '([^'\\n]*)'", log)) {
        if (Game(one[0])) {
            Add(wrong, one[1]);
            Add(wrongNames, one[1]);
        } else {
            Add([one[2] isEqualToString:@"[MISSING]"] ? missing : replace, one[0]);
            Add(names, one[0]);
        }
    }
    if (wrong.count) {
        CrystallCrashReason *reason = [self kind:@"version" names:wrongNames];
        reason.replace = wrong;
        return reason;
    }
    if (missing.count || replace.count) {
        CrystallCrashReason *reason = [self kind:missing.count ? @"missing" : @"old" names:names];
        reason.missing = missing;
        reason.replace = replace;
        return reason;
    }
    NSArray<NSString *> *two = All(@"Mod '([^'\\n]+)' \\(([\\w-]+)\\) \\S+ (?:is incompatible with|breaks|conflicts with) [^\\n]*? of (?:mod )?'([^'\\n]*)' \\(([\\w-]+)\\)", log).firstObject;
    if (two) {
        CrystallCrashReason *reason = [self kind:@"together" names:@[two[0], two[2]]];
        if (!Game(two[1])) reason.off = @[two[1]];
        return reason;
    }

    // Simple Voice Chat's own sound libraries, made for macOS: the next start turns them off (JavaLauncher)
    if (All(@"^# C  \\[lib(?:opus4j|rnnoise4j|speex4j|lame4j)\\.dylib", log).count) return [self kind:@"voice" names:@[]];
    if ([log containsString:@"No space left on device"]) return [self kind:@"space" names:@[]];
    if (All(@"java\\.lang\\.OutOfMemoryError: (Java heap space|GC overhead)", log).count) return [self kind:@"memory" names:@[]];
    if ([log containsString:@"bytes for Chunk::new"] && [log containsString:@"C2Compiler"]) return [self kind:@"compiler" names:@[]];
    if (All(@"There is insufficient memory for the Java Runtime|OutOfMemoryError: unable to create (?:new )?native thread|Could not reserve enough space", log).count) return [self kind:@"toomuch" names:@[]];
    NSArray<NSString *> *java = All(@"UnsupportedClassVersionError: (\\S+) has been compiled by a more recent version of the Java Runtime \\(class file version (\\d+)", log).firstObject;
    if (java) return [self kind:@"java" names:@[[NSString stringWithFormat:@"%d", java[1].intValue - 44]]];
    NSArray<NSString *> *broken = All(@"(?:ZipException|ZipError|Error opening|Invalid or corrupt|Error analyzing|zip END header)[^\\n]*?([^/\\\\\\n:'\"]+\\.jar)", log).firstObject;
    if (broken) return [self kind:@"broken" names:@[broken[0]]];

    // One mod that fails: at its start, or while it changes the game
    NSString *mod = All(@"Could not execute entrypoint stage '[^'\\n]*' due to errors, provided by '([\\w-]+)'", log).lastObject[0];
    if (!mod) mod = All(@"Mixin apply for mod ([\\w-]+) failed", log).lastObject[0];
    if (!mod) mod = All(@"^(?=[^\\n]*(?:InvalidInjectionException|InjectionError|MixinApplyError|MixinTransformerError|InvalidMixinException|Critical injection failure))[^\\n]*\\.json:[^\\n]*? from mod ([\\w-]+)", log).lastObject[0];
    if (mod.length && !Game(mod)) {
        CrystallCrashReason *reason = [self kind:@"mod" names:@[mod]];
        reason.off = @[mod];
        return reason;
    }
    // Only what ended the game: many mods try such a part and go on without it
    NSRange report = [log rangeOfString:@"---- Minecraft Crash Report ----" options:NSBackwardsSearch];
    NSString *end = report.length ? [log substringFromIndex:report.location] : @"";
    if (All(@"UnsatisfiedLinkError: [^\\n]*(?:\\.so|\\.dylib|\\.dll|incompatible platform|not found in java\\.library\\.path)", end).count) return [self kind:@"native" names:@[]];
    if (All(@"Exception reading [^\\n]*level\\.dat", end).count) return [self kind:@"world" names:@[]];
    return nil;
}

@end
