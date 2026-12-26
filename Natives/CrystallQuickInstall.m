#import <CommonCrypto/CommonDigest.h>
#import "CrystallQuickInstall.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"

static NSString *const QIUserAgent = @"Crystall/1.0 (Minecraft launcher for iOS; github.com/Nichtpio1/crystall-ios)";

static void (^changedBlock)(void);
// slug -> "installing" or an error message, while it matters
static NSMutableDictionary<NSString *, NSString *> *jobs;
// slug -> icon URL from Modrinth
static NSMutableDictionary<NSString *, NSString *> *icons;
static BOOL iconsRequested;

@implementation CrystallQuickInstall

+ (void (^)(void))changed {
    return changedBlock;
}

+ (void)setChanged:(void (^)(void))changed {
    changedBlock = [changed copy];
}

+ (void)notify {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (changedBlock) changedBlock();
    });
}

// The mods offered, and the loaders they have builds for
+ (NSArray<NSDictionary *> *)catalog {
    return @[
        @{@"slug": @"fabric-api", @"name": @"Fabric API", @"prefix": @"fabric-api-", @"loaders": @[@"fabric", @"quilt"]},
        @{@"slug": @"sodium", @"name": @"Sodium", @"prefix": @"sodium-", @"loaders": @[@"fabric", @"quilt", @"neoforge"]},
        @{@"slug": @"iris", @"name": @"Iris Shaders", @"prefix": @"iris-", @"loaders": @[@"fabric", @"quilt", @"neoforge"]},
        @{@"slug": @"lithium", @"name": @"Lithium", @"prefix": @"lithium-", @"loaders": @[@"fabric", @"quilt", @"neoforge"]},
        @{@"slug": @"modmenu", @"name": @"Mod Menu", @"prefix": @"modmenu-", @"loaders": @[@"fabric", @"quilt"]},
        @{@"slug": @"simple-voice-chat", @"name": @"Simple Voice Chat", @"prefix": @"voicechat-", @"loaders": @[@"fabric", @"quilt", @"forge", @"neoforge"]}
    ];
}

// What the performance pack installs, in this order
+ (NSArray<NSString *> *)pack {
    return @[@"fabric-api", @"sodium", @"lithium", @"iris"];
}

#pragma mark - The selected profile

+ (NSString *)gameFolder {
    return [NSString stringWithFormat:@"%s/instances/%@/%@", getenv("AME_HOME"),
        getPrefObject(@"general.game_directory"), [PLProfiles resolveKeyForCurrentProfile:@"gameDir"]].stringByStandardizingPath;
}

+ (NSString *)modsFolder {
    return [[self gameFolder] stringByAppendingPathComponent:@"mods"];
}

// The mod loader and Minecraft version of the selected profile's version
+ (NSDictionary *)profileTarget {
    NSString *versionId = PLProfiles.current.selectedProfile[@"lastVersionId"];
    if (![versionId isKindOfClass:NSString.class] || versionId.length == 0 ||
        [versionId containsString:@"/"] || [versionId hasPrefix:@"."]) {
        return @{};
    }
    NSString *path = [NSString stringWithFormat:@"%s/versions/%@/%@.json", getenv("GAME_DIR"), versionId, versionId];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) {
        // "latest-release" and friends, or a version not downloaded yet: plain Minecraft
        return @{@"loader": @"", @"mc": @""};
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    NSString *loader = @"";
    if ([text containsString:@"org.quiltmc:quilt-loader"]) loader = @"quilt";
    else if ([text containsString:@"net.fabricmc:fabric-loader"]) loader = @"fabric";
    else if ([text containsString:@"net.neoforged"]) loader = @"neoforge";
    else if ([text containsString:@"net.minecraftforge"]) loader = @"forge";
    NSString *inherits = json[@"inheritsFrom"];
    NSString *mc = [inherits isKindOfClass:NSString.class] && inherits.length ? inherits : versionId;
    if ([versionId.lowercaseString containsString:@"cleanroom"]) mc = @"1.12.2"; // its file names no other version
    return @{@"loader": loader, @"mc": mc};
}

+ (NSArray<NSString *> *)installedFiles {
    NSMutableArray *jars = [NSMutableArray new];
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self modsFolder] error:nil]) {
        if ([file.pathExtension.lowercaseString isEqualToString:@"jar"]) [jars addObject:file.lowercaseString];
    }
    return jars;
}

+ (BOOL)isInstalled:(NSDictionary *)mod in:(NSArray<NSString *> *)files {
    NSString *prefix = mod[@"prefix"];
    for (NSString *file in files) {
        if (![file hasPrefix:prefix]) continue;
        // Sodium Extra and other add-ons start with the same name
        NSString *rest = [file substringFromIndex:prefix.length];
        if ([rest hasPrefix:@"extra"] || [rest hasPrefix:@"reeses"]) continue;
        return YES;
    }
    return NO;
}

+ (NSDictionary *)stateForSelectedProfile {
    if (!jobs) jobs = [NSMutableDictionary new];
    [self requestIcons];
    NSDictionary *target = [self profileTarget];
    NSString *loader = target[@"loader"] ?: @"";
    NSArray<NSString *> *files = [self installedFiles];
    NSMutableArray *mods = [NSMutableArray new];
    BOOL packDone = YES, packPossible = YES;
    for (NSDictionary *mod in [self catalog]) {
        NSMutableDictionary *entry = [NSMutableDictionary new];
        entry[@"slug"] = mod[@"slug"];
        entry[@"name"] = mod[@"name"];
        if (icons[mod[@"slug"]]) entry[@"icon"] = icons[mod[@"slug"]];
        NSString *job = jobs[mod[@"slug"]];
        BOOL supported = loader.length && [mod[@"loaders"] containsObject:loader];
        BOOL installed = [self isInstalled:mod in:files];
        if ([job isEqualToString:@"installing"]) entry[@"state"] = @"installing";
        else if (installed) entry[@"state"] = @"installed";
        else if (!supported) entry[@"state"] = @"unsupported";
        else if (job) { entry[@"state"] = @"error"; entry[@"error"] = job; }
        else entry[@"state"] = @"available";
        if ([[self pack] containsObject:mod[@"slug"]]) {
            if (!installed) packDone = NO;
            if (!supported && !installed) packPossible = NO;
        }
        [mods addObject:entry];
    }
    return @{
        @"loader": loader,
        @"mc": target[@"mc"] ?: @"",
        @"mods": mods,
        @"pack": packDone ? @"installed" : (packPossible ? ([jobs[@"pack"] isEqualToString:@"installing"] ? @"installing" : @"available") : @"unsupported")
    };
}

#pragma mark - Modrinth

+ (NSMutableURLRequest *)requestFor:(NSURL *)url {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:QIUserAgent forHTTPHeaderField:@"User-Agent"];
    request.timeoutInterval = 30;
    return request;
}

+ (void)getJSON:(NSURL *)url done:(void (^)(id json, NSString *error))done {
    [[NSURLSession.sharedSession dataTaskWithRequest:[self requestFor:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error || status != 200 || !data) {
            done(nil, error.localizedDescription ?: [NSString stringWithFormat:@"Modrinth: HTTP %ld", (long)status]);
            return;
        }
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        done(json, json ? nil : @"Modrinth sent an unexpected answer");
    }] resume];
}

+ (NSString *)jsonList:(NSArray *)items {
    NSData *data = [NSJSONSerialization dataWithJSONObject:items options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (NSString *)queryEscape:(NSString *)text {
    return [text stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
}

+ (void)requestIcons {
    if (iconsRequested) return;
    iconsRequested = YES;
    if (!icons) icons = [NSMutableDictionary new];
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.quickInstallIcons"];
    if ([saved isKindOfClass:NSDictionary.class]) [icons addEntriesFromDictionary:saved];
    NSMutableArray *slugs = [NSMutableArray new];
    for (NSDictionary *mod in [self catalog]) [slugs addObject:mod[@"slug"]];
    NSURL *url = [NSURL URLWithString:[@"https://api.modrinth.com/v2/projects?ids=" stringByAppendingString:[self queryEscape:[self jsonList:slugs]]]];
    [self getJSON:url done:^(id json, NSString *error) {
        if (![json isKindOfClass:NSArray.class]) return;
        NSMutableDictionary *found = [NSMutableDictionary new];
        for (NSDictionary *project in json) {
            if (![project isKindOfClass:NSDictionary.class]) continue;
            NSString *slug = project[@"slug"], *icon = project[@"icon_url"];
            if ([slug isKindOfClass:NSString.class] && [icon isKindOfClass:NSString.class] && [icon hasPrefix:@"https://"]) {
                found[slug] = icon;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [icons addEntriesFromDictionary:found];
            [NSUserDefaults.standardUserDefaults setObject:icons forKey:@"crystall.quickInstallIcons"];
            if (changedBlock) changedBlock();
        });
    }];
}

// The newest version of a project for this loader and Minecraft version (releases first)
+ (void)versionOf:(NSString *)project loader:(NSString *)loader mc:(NSString *)mc done:(void (^)(NSDictionary *version, NSString *error))done {
    // Fabric mods run on Quilt too
    NSArray *loaders = [loader isEqualToString:@"quilt"] ? @[@"quilt", @"fabric"] : @[loader];
    NSString *address = [NSString stringWithFormat:@"https://api.modrinth.com/v2/project/%@/version?loaders=%@&game_versions=%@",
        [self queryEscape:project], [self queryEscape:[self jsonList:loaders]], [self queryEscape:[self jsonList:@[mc]]]];
    [self getJSON:[NSURL URLWithString:address] done:^(id json, NSString *error) {
        if (![json isKindOfClass:NSArray.class]) {
            done(nil, error);
            return;
        }
        NSDictionary *best = nil;
        for (NSDictionary *version in json) {
            if (![version isKindOfClass:NSDictionary.class]) continue;
            if (!best) best = version;
            if ([version[@"version_type"] isEqual:@"release"]) {
                best = version;
                break;
            }
        }
        done(best, best ? nil : [NSString stringWithFormat:localize(@"crystall.quick.none_for", nil), mc]);
    }];
}

static NSString *sha1Of(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!data) return nil;
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString new];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// The start of a file name without its version: "sodium-fabric-0.6.13+mc1.21.jar" -> "sodium-fabric"
static NSString *nameStem(NSString *filename) {
    NSString *name = filename.lowercaseString.stringByDeletingPathExtension;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[-_+]v?[0-9]" options:0 error:nil];
    NSTextCheckingResult *match = [re firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
    return match ? [name substringToIndex:match.range.location] : name;
}

// Installs a version's file and, first, the mods it needs. seen stops loops.
+ (void)installProject:(NSString *)project loader:(NSString *)loader mc:(NSString *)mc folder:(NSString *)folder seen:(NSMutableSet *)seen done:(void (^)(NSString *error))done {
    if ([seen containsObject:project]) {
        done(nil);
        return;
    }
    [seen addObject:project];
    [self versionOf:project loader:loader mc:mc done:^(NSDictionary *version, NSString *error) {
        if (!version) {
            done(error);
            return;
        }
        NSMutableArray<NSString *> *needed = [NSMutableArray new];
        for (NSDictionary *dep in version[@"dependencies"]) {
            if ([dep isKindOfClass:NSDictionary.class] && [dep[@"dependency_type"] isEqual:@"required"] &&
                [dep[@"project_id"] isKindOfClass:NSString.class]) {
                [needed addObject:dep[@"project_id"]];
            }
        }
        [self installEach:needed loader:loader mc:mc folder:folder seen:seen done:^(NSString *depError) {
            if (depError) {
                done(depError);
                return;
            }
            [self downloadFileOf:version folder:folder done:done];
        }];
    }];
}

+ (void)installEach:(NSArray<NSString *> *)projects loader:(NSString *)loader mc:(NSString *)mc folder:(NSString *)folder seen:(NSMutableSet *)seen done:(void (^)(NSString *error))done {
    if (projects.count == 0) {
        done(nil);
        return;
    }
    [self installProject:projects.firstObject loader:loader mc:mc folder:folder seen:seen done:^(NSString *error) {
        if (error) {
            done(error);
            return;
        }
        [self installEach:[projects subarrayWithRange:NSMakeRange(1, projects.count - 1)] loader:loader mc:mc folder:folder seen:seen done:done];
    }];
}

// folder: of the instance the installation began for, which may no longer be the chosen one
+ (void)downloadFileOf:(NSDictionary *)version folder:(NSString *)folder done:(void (^)(NSString *error))done {
    NSArray *files = version[@"files"];
    NSDictionary *file = nil;
    for (NSDictionary *f in files) {
        if (![f isKindOfClass:NSDictionary.class]) continue;
        if (!file || [f[@"primary"] boolValue]) file = f;
        if ([f[@"primary"] boolValue]) break;
    }
    NSString *filename = file[@"filename"];
    NSURL *url = [file[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:file[@"url"]] : nil;
    NSString *sha1 = [file[@"hashes"] isKindOfClass:NSDictionary.class] ? file[@"hashes"][@"sha1"] : nil;
    if (![filename isKindOfClass:NSString.class] || ![filename.lowercaseString hasSuffix:@".jar"] ||
        [filename containsString:@"/"] || [filename hasPrefix:@"."] ||
        ![url.scheme isEqualToString:@"https"] || ![url.host hasSuffix:@"modrinth.com"]) {
        done(localize(@"crystall.quick.bad_file", nil));
        return;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    // Already there (maybe an older version): keep what the player has
    NSString *stem = nameStem(filename);
    for (NSString *existing in [fm contentsOfDirectoryAtPath:folder error:nil]) {
        if ([existing.pathExtension.lowercaseString isEqualToString:@"jar"] && [nameStem(existing) isEqualToString:stem]) {
            done(nil);
            return;
        }
    }
    [[NSURLSession.sharedSession downloadTaskWithRequest:[self requestFor:url] completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error || status != 200 || !location) {
            done(error.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status]);
            return;
        }
        if ([sha1 isKindOfClass:NSString.class] && ![sha1Of(location.path) isEqualToString:sha1.lowercaseString]) {
            done(localize(@"crystall.quick.checksum", nil));
            return;
        }
        [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *target = [folder stringByAppendingPathComponent:filename];
        [fm removeItemAtPath:target error:nil];
        NSError *moveError = nil;
        if (![fm moveItemAtPath:location.path toPath:target error:&moveError]) {
            done(moveError.localizedDescription);
            return;
        }
        NSLog(@"[QuickInstall] Installed %@", filename);
        done(nil);
    }] resume];
}

#pragma mark - Mods a crash asks for

+ (NSDictionary *)targetOfSelectedProfile { return [self profileTarget]; }

// Where a mod's id is not its name on Modrinth
static NSString *projectOf(NSString *mod) {
    if ([mod hasPrefix:@"cardinal-components"]) return @"cardinal-components-api";
    // The parts of Fabric API have ids of their own
    if ([mod isEqualToString:@"fabric"] || ([mod hasPrefix:@"fabric-"] && [mod containsString:@"-v"])) return @"fabric-api";
    return @{@"voicechat": @"simple-voice-chat", @"architectury": @"architectury-api", @"yet_another_config_lib_v3": @"yacl", @"yet-another-config-lib": @"yacl",
        @"puzzleslib": @"puzzles-lib", @"owo": @"owo-lib", @"owo-lib": @"owo-lib", @"forgeconfigapiport": @"forge-config-api-port", @"resourcefullib": @"resourceful-lib",
        @"resourcefulconfig": @"resourceful-config", @"bookshelf": @"bookshelf-lib", @"cloth-config2": @"cloth-config", @"cloth_config": @"cloth-config",
        @"fabric_language_kotlin": @"fabric-language-kotlin", @"kotlinforforge": @"kotlin-for-forge", @"moonlight": @"moonlight", @"supermartijn642corelib": @"supermartijn642s-core-lib",
        @"supermartijn642configlib": @"supermartijn642s-config-lib", @"libipn": @"libipn", @"cristellib": @"cristel-lib", @"ferritecore": @"ferrite-core"}[mod] ?: mod;
}

+ (void)installMods:(NSArray<NSString *> *)ids done:(void (^)(NSArray<NSString *> *, NSString *))done {
    NSDictionary *target = [self profileTarget];
    NSString *loader = target[@"loader"], *mc = target[@"mc"], *folder = [self modsFolder];
    if (!loader.length || !mc.length) {
        done(ids, nil);
        return;
    }
    [self installMods:ids loader:loader mc:mc folder:folder seen:[NSMutableSet new] failed:[NSMutableArray new] error:nil done:done];
}

+ (void)installMods:(NSArray<NSString *> *)ids loader:(NSString *)loader mc:(NSString *)mc folder:(NSString *)folder seen:(NSMutableSet *)seen
             failed:(NSMutableArray<NSString *> *)failed error:(NSString *)last done:(void (^)(NSArray<NSString *> *, NSString *))done {
    if (!ids.count) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(failed, last); });
        return;
    }
    NSString *mod = ids.firstObject;
    void (^next)(NSString *) = ^(NSString *error) {
        if (error) [failed addObject:mod];
        [self installMods:[ids subarrayWithRange:NSMakeRange(1, ids.count - 1)] loader:loader mc:mc folder:folder seen:seen failed:failed error:error ?: last done:done];
    };
    NSURL *about = [NSURL URLWithString:[@"https://api.modrinth.com/v2/project/" stringByAppendingString:[self queryEscape:projectOf(mod)]]];
    [self getJSON:about done:^(id project, NSString *error) {
        // Anyone can take a name there: only mods that many people use are put in without the player having chosen them
        BOOL known = [project isKindOfClass:NSDictionary.class] && [project[@"downloads"] isKindOfClass:NSNumber.class] && [project[@"downloads"] longLongValue] >= 100000
            && [project[@"project_type"] isEqual:@"mod"] && [project[@"id"] isKindOfClass:NSString.class];
        if (!known) next(error ?: @"Modrinth");
        else [self installProject:project[@"id"] loader:loader mc:mc folder:folder seen:seen done:next];
    }];
}

#pragma mark - Installing

+ (void)install:(NSString *)slug {
    if (!jobs) jobs = [NSMutableDictionary new];
    if ([jobs[slug] isEqualToString:@"installing"]) return;
    NSDictionary *target = [self profileTarget];
    NSString *loader = target[@"loader"], *mc = target[@"mc"], *folder = [self modsFolder];
    if (loader.length == 0 || mc.length == 0 || !folder) return;

    NSArray<NSString *> *slugs;
    if ([slug isEqualToString:@"pack"]) {
        NSMutableArray *list = [NSMutableArray new];
        NSArray<NSString *> *files = [self installedFiles];
        for (NSDictionary *mod in [self catalog]) {
            if ([[self pack] containsObject:mod[@"slug"]] && [mod[@"loaders"] containsObject:loader] && ![self isInstalled:mod in:files]) {
                [list addObject:mod[@"slug"]];
            }
        }
        slugs = list;
    } else {
        NSDictionary *mod = nil;
        for (NSDictionary *m in [self catalog]) if ([m[@"slug"] isEqualToString:slug]) mod = m;
        if (!mod || ![mod[@"loaders"] containsObject:loader]) return;
        slugs = @[slug];
    }
    if (slugs.count == 0) return;
    if ([slug isEqualToString:@"pack"]) jobs[@"pack"] = @"installing";
    for (NSString *s in slugs) jobs[s] = @"installing";
    if (changedBlock) changedBlock();

    NSMutableSet *seen = [NSMutableSet new];
    __block NSUInteger index = 0;
    __block void (^next)(void);
    void (^step)(void) = ^{
        if (index >= slugs.count) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [jobs removeObjectForKey:@"pack"];
                if (changedBlock) changedBlock();
            });
            next = nil;
            return;
        }
        NSString *current = slugs[index++];
        [self installProject:current loader:loader mc:mc folder:folder seen:seen done:^(NSString *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) jobs[current] = error;
                else [jobs removeObjectForKey:current];
                if (changedBlock) changedBlock();
                if (next) next();
            });
        }];
    };
    next = step;
    step();
}

@end
