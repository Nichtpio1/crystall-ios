#import "CrystallSteamFiles.h"
#import "UnzipKit.h"
#import "utils.h"
#import <CommonCrypto/CommonDigest.h>
#import <GameController/GameController.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>

static NSString *const CSOrigin = @"https://client-update.akamai.steamstatic.com/";
static NSString *const CSRoot = @"drive_c/Program Files (x86)/Steam";

// The client builds the engine supports (SteamRuntimeFiles.builds)
static NSArray<NSDictionary *> *CSBuilds(void) {
    return @[
        @{@"id": @202601, @"client": @"71b391fe9f3e2006cbc81a5c75eef3eb4186012deabfdb2c8b7e8d4850ecf640", @"packages": @[
            @[@"bins_win32.zip.23e34a6d4b10596a44561a5100dac5585d2517da", @59544006, @"8b712b2a3412a9066b7725f4e1c5cef9a7ca5b187b6585a5b92d25d09df0ba62"],
            @[@"bins_win64_win32.zip.f29d67dc38a4be027f1734802697c668621a6da1", @10509550, @"345f6e4bdc19b27ae53bf752c21e2d894e0e899d94823222fb426e890d1226b5"],
            @[@"steam_win32.zip.3e96965d109fc2d4cc14206b2fc4ec960a746ed3", @2307664, @"1369615c795b60de822876b4dc4042186cf58d0dc8f63ea1371167f667e16925"]]},
        @{@"id": @202609, @"client": @"caba4826aa3501039d095aee1843a6bfb270fb43a3ab4455b2d6733223579fee", @"packages": @[
            @[@"bins_win64.zip.36f5d9202e79ab2aa3e3c5902e84bbd799d31fc0", @63700191, @"93f5b6bea0267fd85dc8cc823fdab5c5fb55d7f3a1deab0598acefef0e133bce"],
            @[@"steam_win64_steamrow.zip.6f024698857e81681cf673422a8c1a4d06e2be7f", @2668385, @"5dbc39918056cc8b7815daaa181eb3fa19a264b25dab33f3d1ad631b79ee3bb8"]]},
        @{@"id": @202611, @"client": @"669fa08e259277fbf5a1dfe15ce88afe734e89151194304b44d92f418dcc985b", @"packages": @[
            @[@"bins_win64.zip.119a215939f1426cff28bdf03a5c55fcd865720c", @64658652, @"5c9337cc6712adc696db81d483cc63663559bcf8604539f6b745883f505526d6"],
            @[@"steam_win64_steamrow.zip.42bca491d43dcfea62720044b1b8abdbb185b3fc", @2696423, @"3f23dea515f9ef1470fd69283603f6852a823598de0b11f743f97592e27bf49f"]]},
    ];
}

// The build the engine would download: its own setting, else the first
static NSDictionary *CSChosenBuild(void) {
    NSInteger chosen = [NSUserDefaults.standardUserDefaults integerForKey:@"bcd.dock.clientBuild"];
    for (NSDictionary *build in CSBuilds()) {
        if ([build[@"id"] integerValue] == chosen) return build;
    }
    return CSBuilds().firstObject;
}

static NSString *CSPrefix(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"wine"];
}

static NSString *CSStage(void) {
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    return [caches stringByAppendingPathComponent:@"CrystallSteamFiles"];
}

static NSString *CSSHA256(NSString *path) {
    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    [stream open];
    if (!stream || stream.streamStatus == NSStreamStatusError) return nil;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    NSMutableData *buffer = [NSMutableData dataWithLength:1 << 20];
    NSInteger count;
    while ((count = [stream read:buffer.mutableBytes maxLength:buffer.length]) > 0) {
        CC_SHA256_Update(&context, buffer.bytes, (CC_LONG)count);
    }
    [stream close];
    if (count < 0) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *text = [NSMutableString new];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [text appendFormat:@"%02x", digest[i]];
    return text;
}

static BOOL CSSupported(NSString *clientPath) {
    NSString *sha = CSSHA256(clientPath);
    if (!sha) return YES; // unreadable right now: leave it alone, as the engine does
    for (NSDictionary *build in CSBuilds()) {
        if ([build[@"client"] isEqualToString:sha]) return YES;
    }
    return NO;
}

static NSError *CSError(NSString *text) {
    return [NSError errorWithDomain:@"CrystallSteamFiles" code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

// A function of the engine that its library does not export: looked up in its symbol table
static void *CSEngineFunction(NSString *enginePath, const char *name) {
    NSString *file = enginePath.lastPathComponent;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *image = _dyld_get_image_name(i);
        if (!image || ![@(image).lastPathComponent isEqualToString:file]) continue;
        const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(i);
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct symtab_command *symtab = NULL;
        const struct segment_command_64 *linkedit = NULL;
        const uint8_t *at = (const uint8_t *)(header + 1);
        for (uint32_t c = 0; c < header->ncmds; c++) {
            const struct load_command *command = (const struct load_command *)at;
            if (command->cmd == LC_SYMTAB) symtab = (const struct symtab_command *)command;
            if (command->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)command)->segname, SEG_LINKEDIT)) {
                linkedit = (const struct segment_command_64 *)command;
            }
            at += command->cmdsize;
        }
        if (!symtab || !linkedit) return NULL;
        const uint8_t *base = (const uint8_t *)(uintptr_t)(slide + linkedit->vmaddr - linkedit->fileoff);
        const struct nlist_64 *symbols = (const struct nlist_64 *)(base + symtab->symoff);
        const char *strings = (const char *)(base + symtab->stroff);
        for (uint32_t s = 0; s < symtab->nsyms; s++) {
            if ((symbols[s].n_type & N_STAB) || (symbols[s].n_type & N_TYPE) != N_SECT) continue;
            if (!strcmp(strings + symbols[s].n_un.n_strx, name)) return (void *)(uintptr_t)(symbols[s].n_value + slide);
        }
        return NULL;
    }
    return NULL;
}

#pragma mark - The Windows registry (SteamRuntimeFiles.registry)

static NSString *CSRegistryValue(NSString *line, NSString *prefix) {
    NSString *rest = [line substringFromIndex:prefix.length];
    if (rest.length < 2 || ![rest hasPrefix:@"\""] || ![rest hasSuffix:@"\""]) return nil;
    return [[rest substringWithRange:NSMakeRange(1, rest.length - 2)] stringByReplacingOccurrencesOfString:@"\\\\" withString:@"\\"];
}

// Whether the Steam a registry value names is gone (or is the engine's separate desktop client)
static BOOL CSStaleValue(NSString *value) {
    NSString *lower = value.lowercaseString;
    if ([lower hasPrefix:@"c:\\program files (x86)\\steam desktop"]) return YES;
    if (![lower hasPrefix:@"c:\\"]) return NO;
    NSString *folder = [[CSPrefix() stringByAppendingPathComponent:@"drive_c"] stringByAppendingPathComponent:
        [[value substringFromIndex:3] stringByReplacingOccurrencesOfString:@"\\" withString:@"/"]];
    if ([lower hasSuffix:@".exe"] || [lower hasSuffix:@".dll"]) folder = folder.stringByDeletingLastPathComponent;
    return ![NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:@"steam.exe"]];
}

static NSString *CSRegistry(NSString *text, BOOL machine, NSError **error) {
    if (![text hasPrefix:@"WINE REGISTRY Version 2"]) {
        *error = CSError(@"The Windows folder isn't ready");
        return nil;
    }
    NSString *root = @"C:\\\\Program Files (x86)\\\\Steam";
    NSArray *sections = machine
        ? @[@[@"Software\\\\Valve\\\\Steam", @[@[@"InstallPath", root]]],
            @[@"Software\\\\Wow6432Node\\\\Valve\\\\Steam", @[@[@"InstallPath", root]]]]
        : @[@[@"Software\\\\Valve\\\\Steam", @[@[@"SteamPath", root], @[@"SteamExe", [root stringByAppendingString:@"\\\\steam.exe"]]]],
            @[@"Software\\\\Valve\\\\Steam\\\\ActiveProcess",
              @[@[@"SteamClientDll", [root stringByAppendingString:@"\\\\steamclient.dll"]],
                @[@"SteamClientDll64", [root stringByAppendingString:@"\\\\steamclient64.dll"]]]]];
    NSMutableArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"].mutableCopy;
    for (NSArray *section in sections) {
        NSString *header = [NSString stringWithFormat:@"[%@]", section[0]];
        NSUInteger start = [lines indexOfObjectPassingTest:^BOOL(NSString *line, NSUInteger i, BOOL *stop) {
            return [line.lowercaseString hasPrefix:header.lowercaseString];
        }];
        if (start == NSNotFound) {
            [lines addObjectsFromArray:@[@"", header]];
            for (NSArray *value in section[1]) [lines addObject:[NSString stringWithFormat:@"\"%@\"=\"%@\"", value[0], value[1]]];
            [lines addObject:@""];
            continue;
        }
        NSUInteger end = start + 1;
        while (end < lines.count && ![lines[end] hasPrefix:@"["]) end++;
        NSMutableArray *additions = [NSMutableArray new];
        for (NSArray *value in section[1]) {
            NSString *prefix = [NSString stringWithFormat:@"\"%@\"=", value[0]];
            NSString *expected = [NSString stringWithFormat:@"%@\"%@\"", prefix, value[1]];
            BOOL found = NO;
            for (NSUInteger i = start + 1; i < end; i++) {
                if (![lines[i].lowercaseString hasPrefix:prefix.lowercaseString]) continue;
                found = YES;
                if ([lines[i] isEqualToString:expected]) break;
                NSString *old = CSRegistryValue(lines[i], prefix);
                if (!old || !CSStaleValue(old)) {
                    *error = CSError(@"Another Steam is set up in the Windows folder");
                    return nil;
                }
                lines[i] = expected;
                break;
            }
            if (!found) [additions addObject:expected];
        }
        [lines insertObjects:additions atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(end, additions.count)]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

#pragma mark - Download

@interface CSDownload : NSObject <NSURLSessionDownloadDelegate>
@property(nonatomic) NSURLSession *session;
@property(nonatomic) NSDictionary *build;
@property(nonatomic) NSUInteger index;
@property(nonatomic) int64_t done, total;
@property(nonatomic, copy) void (^progress)(double fraction);
@property(nonatomic, copy) void (^finished)(NSError *error);
@property(nonatomic) NSError *failure;
@end

@implementation CSDownload

- (void)start {
    [NSFileManager.defaultManager removeItemAtPath:CSStage() error:nil];
    for (NSArray *package in self.build[@"packages"]) self.total += [package[1] longLongValue];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 60;
    configuration.timeoutIntervalForResource = 1800;
    self.session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:nil];
    [self next];
}

- (void)next {
    NSString *file = self.build[@"packages"][self.index][0];
    [[self.session downloadTaskWithURL:[NSURL URLWithString:[CSOrigin stringByAppendingString:file]]] resume];
}

- (void)cancel {
    self.finished = nil;
    [self.session invalidateAndCancel];
    [NSFileManager.defaultManager removeItemAtPath:CSStage() error:nil];
}

- (void)end:(NSError *)error {
    [self.session finishTasksAndInvalidate];
    if (error) [NSFileManager.defaultManager removeItemAtPath:CSStage() error:nil];
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^finished)(NSError *) = self.finished;
        self.finished = nil;
        if (finished) finished(error);
    });
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)bytes
 totalBytesWritten:(int64_t)written totalBytesExpectedToWrite:(int64_t)expected {
    double fraction = self.total ? MIN(1, (double)(self.done + written) / self.total) : 0;
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.finished && self.progress) self.progress(fraction); });
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    NSArray *package = self.build[@"packages"][self.index];
    NSInteger status = [task.response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)task.response).statusCode : 0;
    if (status != 200) {
        self.failure = CSError([NSString stringWithFormat:@"Steam's server answered %ld", (long)status]);
        return;
    }
    // Exactly the files the engine knows, or none
    if (![CSSHA256(location.path) isEqualToString:package[2]]) {
        self.failure = CSError(@"The download arrived damaged");
        return;
    }
    NSError *error;
    if (![self unpack:location.path error:&error]) self.failure = error ?: CSError(@"The download could not be unpacked");
}

- (BOOL)unpack:(NSString *)path error:(NSError **)error {
    UZKArchive *archive = [[UZKArchive alloc] initWithPath:path error:error];
    NSArray<UZKFileInfo *> *files = [archive listFileInfo:error];
    if (!files.count) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (UZKFileInfo *info in files) {
        @autoreleasepool {
            NSString *name = [info.filename stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
            if (info.isDirectory || [name hasSuffix:@"/"]) continue;
            if ([name hasPrefix:@"/"] || [name.pathComponents containsObject:@".."]) {
                *error = CSError(@"The download has a bad file name");
                return NO;
            }
            NSData *data = [archive extractData:info error:error];
            if (!data) return NO;
            NSString *target = [CSStage() stringByAppendingPathComponent:name];
            if (![fm createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error] ||
                ![data writeToFile:target options:NSDataWritingAtomic error:error]) return NO;
        }
    }
    return YES;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    error = self.failure ?: error;
    if (error) {
        [self end:error];
        return;
    }
    self.done += [self.build[@"packages"][self.index][1] longLongValue];
    if (++self.index < [self.build[@"packages"] count]) {
        [self next];
        return;
    }
    NSString *client = CSSHA256([CSStage() stringByAppendingPathComponent:@"steamclient64.dll"]);
    [self end:[client isEqualToString:self.build[@"client"]] ? nil : CSError(@"The download is incomplete")];
}

@end

#pragma mark -

@implementation CrystallSteamFiles

+ (BOOL)needed {
    NSString *client = [[CSPrefix() stringByAppendingPathComponent:CSRoot] stringByAppendingPathComponent:@"steamclient64.dll"];
    return ![NSFileManager.defaultManager fileExistsAtPath:client] || !CSSupported(client);
}

// A whole download of an earlier try that was not put in place yet
+ (BOOL)downloaded {
    NSString *sha = CSSHA256([CSStage() stringByAppendingPathComponent:@"steamclient64.dll"]);
    return [sha isEqualToString:CSChosenBuild()[@"client"]]
        && [NSFileManager.defaultManager fileExistsAtPath:[CSStage() stringByAppendingPathComponent:@"steam.exe"]];
}

+ (void)downloadFrom:(UIViewController *)presenter then:(void (^)(void))then {
    if (!self.needed || self.downloaded) {
        then();
        return;
    }
    UIViewController *top = presenter.view.window.rootViewController ?: presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.games.steamfiles.title", nil)
        message:[NSString stringWithFormat:localize(@"crystall.games.steamfiles", nil), 0] preferredStyle:UIAlertControllerStyleAlert];
    CSDownload *download = [CSDownload new];
    download.build = CSChosenBuild();
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"files.cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        [download cancel];
    }]];
    __weak UIAlertController *weakAlert = alert;
    download.progress = ^(double fraction) {
        weakAlert.message = [NSString stringWithFormat:localize(@"crystall.games.steamfiles", nil), (int)(fraction * 100)];
    };
    download.finished = ^(NSError *error) {
        NSLog(@"[Games] Steam's files: %@", error ? error.localizedDescription : @"downloaded");
        [weakAlert dismissViewControllerAnimated:YES completion:^{
            if (!error) {
                then();
                return;
            }
            UIAlertController *failed = [UIAlertController alertControllerWithTitle:localize(@"crystall.games.steamfiles.failed", nil)
                message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            UIAlertAction *again = [UIAlertAction actionWithTitle:localize(@"crystall.games.steamfiles.again", nil)
                style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    [self downloadFrom:presenter then:then];
                }];
            [failed addAction:again];
            [failed addAction:[UIAlertAction actionWithTitle:localize(@"crystall.games.steamfiles.without", nil)
                style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) { then(); }]];
            failed.preferredAction = again;
            [top presentViewController:failed animated:YES completion:nil];
        }];
    };
    [top presentViewController:alert animated:YES completion:^{ [download start]; }];
}

+ (void)installWithEngine:(NSString *)enginePath {
    if (!self.needed || !self.downloaded) return;
    int (*processRuns)(void) = CSEngineFunction(enginePath, "_wine_process_is_running");
    int (*serverRuns)(void) = CSEngineFunction(enginePath, "_wineserver_is_running");
    void (*seed)(const char *) = CSEngineFunction(enginePath, "_madeira_seed_prefix_if_needed");
    if (!processRuns || !serverRuns || !seed || processRuns() || serverRuns()) {
        NSLog(@"[Games] Steam's files stay in the cache: the engine is busy or has changed");
        return;
    }
    NSError *error;
    if ([self install:seed error:&error]) {
        NSLog(@"[Games] Steam's files are in place");
    } else {
        NSLog(@"[Games] Steam's files could not be put in place: %@", error.localizedDescription);
    }
}

+ (BOOL)install:(void (*)(const char *))seed error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *prefix = CSPrefix(), *root = [prefix stringByAppendingPathComponent:CSRoot];
    seed(prefix.fileSystemRepresentation); // the Windows folder, on the first start

    NSMutableDictionary<NSString *, NSString *> *registry = [NSMutableDictionary new];
    for (NSString *file in @[@"system.reg", @"user.reg"]) {
        NSString *path = [prefix stringByAppendingPathComponent:file];
        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:error];
        if (!text) return NO;
        NSString *changed = CSRegistry(text, [file isEqualToString:@"system.reg"], error);
        if (!changed) return NO;
        if (![changed isEqualToString:text]) registry[path] = changed;
    }

    // The new folder takes the old one's place whole. The old one stays beside it; games, saves and settings move over.
    NSString *aside;
    if ([fm fileExistsAtPath:root]) {
        aside = [root stringByAppendingFormat:@".replaced-%.0f", NSDate.date.timeIntervalSince1970];
        if (![fm moveItemAtPath:root toPath:aside error:error]) return NO;
    } else if (![fm createDirectoryAtPath:root.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error]) {
        return NO;
    }
    if (![fm moveItemAtPath:CSStage() toPath:root error:error]) {
        if (aside) [fm moveItemAtPath:aside toPath:root error:nil];
        return NO;
    }
    for (NSString *folder in aside ? @[@"steamapps", @"userdata", @"config", @"depotcache"] : @[]) {
        NSString *old = [aside stringByAppendingPathComponent:folder], *new = [root stringByAppendingPathComponent:folder];
        if ([fm fileExistsAtPath:old] && ![fm fileExistsAtPath:new]) [fm moveItemAtPath:old toPath:new error:nil];
    }
    for (NSString *path in registry) {
        NSString *backup = [path stringByAppendingString:@".dock-setup-bak"];
        if (![fm fileExistsAtPath:backup]) [fm copyItemAtPath:path toPath:backup error:nil];
        if (![registry[path] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:error]) return NO;
    }
    return YES;
}

@end

#pragma mark - Minecraft Legends' buttons

static NSString *CLPad(NSDictionary *control) {
    NSDictionary *action = control[@"action"];
    NSDictionary *pad = [action isKindOfClass:NSDictionary.class] ? action[@"pad"] : nil;
    NSString *name = [pad isKindOfClass:NSDictionary.class] ? pad[@"_0"] : nil;
    return [name isKindOfClass:NSString.class] ? name : nil;
}

// The engine's first layout for Legends, with every button where the engine put it
static BOOL CLUntouched(NSArray *controls) {
    if (![controls isKindOfClass:NSArray.class] || controls.count != 18) return NO;
    NSMutableDictionary<NSString *, NSDictionary *> *byName = [NSMutableDictionary new];
    for (NSDictionary *control in controls) {
        NSString *name = [control isKindOfClass:NSDictionary.class] ? CLPad(control) : nil;
        if (!name) return NO;
        byName[name] = control;
    }
    NSDictionary *face = byName[@"LB"][@"face"];
    if (![face isKindOfClass:NSDictionary.class] || ![face[@"text"] isEqual:@"◀ Bar"]) return NO;
    double (^x)(NSString *) = ^(NSString *name) { return [byName[name][@"nx"] doubleValue]; };
    double (^y)(NSString *) = ^(NSString *name) { return [byName[name][@"ny"] doubleValue]; };
    double (^size)(NSString *) = ^(NSString *name) { return [byName[name][@"scale"] doubleValue]; };
    BOOL (^same)(double, double) = ^BOOL(double a, double b) { return fabs(a - b) < 0.002; };
    return same(x(@"D↑"), x(@"D↓")) && same(y(@"D←"), y(@"D→")) && same(x(@"Y"), x(@"A")) && same(y(@"X"), y(@"B"))
        && same(x(@"LT"), x(@"LB")) && same(x(@"RT"), x(@"RB")) && same(y(@"LS"), y(@"RS")) && same(y(@"LT"), y(@"RT"))
        && same(size(@"A"), size(@"B")) && same(size(@"LS"), size(@"RS")) && same(size(@"D↑"), size(@"D→"));
}

// Positions are in points from the screen's edges, times k: 1 on an iPhone, 1.3 on an iPad
static NSArray *CLLayout(CGSize screen, UIEdgeInsets safe) {
    if (screen.height > screen.width) { // the engine turns to landscape
        CGFloat side = MAX(safe.top, safe.bottom);
        screen = CGSizeMake(screen.height, screen.width);
        safe = UIEdgeInsetsMake(0, side, MIN(safe.bottom, 21), side);
    }
    double W = screen.width, H = screen.height;
    double L = MAX(safe.left, 16), R = MAX(safe.right, 16), T = MAX(safe.top, 8), B = MAX(safe.bottom, 8);
    double k = MIN(MAX(H / 400, 1.0), 1.3);
    NSMutableArray *out = [NSMutableArray new];
    // d: the diameter of a round button, or the side of the square a rectangle has the area of
    void (^add)(NSString *, NSString *, NSString *, double, double, double) =
        ^(NSString *pad, NSString *text, NSString *shape, double d, double x, double y) {
        NSMutableDictionary *control = @{
            @"id": NSUUID.UUID.UUIDString, @"nx": @(x / W), @"ny": @(y / H), @"scale": @(d * k / 64),
            @"action": @{@"pad": @{@"_0": pad}},
        }.mutableCopy;
        if (text) {
            NSMutableDictionary *face = @{@"text": text, @"shape": shape}.mutableCopy;
            if ([shape isEqualToString:@"rectangle"]) face[@"aspect"] = @1.25;
            control[@"face"] = face;
        }
        [out addObject:control];
    };
    NSString *round = @"circle", *wide = @"rectangle", *square = @"square";
    // Left thumb
    add(@"LS", nil, round, 100, L + 76 * k, H - B - 64 * k);
    add(@"L3", @"» Sprint", round, 52, L + 160 * k, H - B - 36 * k);
    add(@"LT", @"◎ View", wide, 56, L + 44 * k, H - B - 184 * k);
    // Right thumb
    add(@"RS", nil, round, 80, W - R - 192 * k, H - B - 52 * k);
    add(@"B", @"⚔\uFE0E Attack", round, 80, W - R - 46 * k, H - B - 48 * k);
    add(@"A", @"▲ Jump", round, 54, W - R - 114 * k, H - B - 92 * k);
    add(@"X", @"⚑ Lure", round, 54, W - R - 42 * k, H - B - 124 * k);
    add(@"Y", @"➤ Order", round, 54, W - R - 104 * k, H - B - 162 * k);
    add(@"R3", @"♫ Songs", round, 50, W - R - 166 * k, H - B - 134 * k);
    add(@"RT", @"✔\uFE0E Use", wide, 56, W - R - 38 * k, H - B - 186 * k);
    // The hotbar, at the edges: next to the game's own bar they covered the subtitles
    add(@"LB", @"◀\uFE0E", square, 46, L + 38 * k, H - B - 236 * k);
    add(@"RB", @"▶\uFE0E", square, 46, W - R - 38 * k, H - B - 238 * k);
    // The four hotbars, then Map and Menu left of the engine's menu button
    double rowY = T + 34 * k;
    add(@"D↑", @"❖ Gather", wide, 59, L + 40 * k, rowY);
    add(@"D←", @"⚒\uFE0E Build", wide, 59, L + 112 * k, rowY);
    add(@"D↓", @"⚔\uFE0E Fight", wide, 59, L + 184 * k, rowY);
    add(@"D→", @"⇧ Upgrade", wide, 59, L + 256 * k, rowY);
    add(@"Menu", @"☰ Menu", wide, 59, W - R - 44 - 40 * k, rowY);
    add(@"View", @"◈ Map", wide, 59, W - R - 44 - 112 * k, rowY);
    return out;
}

// Until 1.0b96 ◀ and ▶ were at the bottom, over the subtitles. Where the player did not move them they go to their new place
static BOOL CLMoveBarButtons(NSDictionary *entry, CGSize screen, UIEdgeInsets safe) {
    NSArray *controls = entry[@"controls"];
    NSString *key = @"crystall.games.legends.bar_buttons";
    if ([entry[@"steamAppID"] intValue] != 1928870 || ![controls isKindOfClass:NSArray.class] || [NSUserDefaults.standardUserDefaults boolForKey:key]) return NO;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:key];
    NSMutableDictionary<NSString *, NSDictionary *> *places = [NSMutableDictionary new];
    for (NSDictionary *control in CLLayout(screen, safe)) places[CLPad(control)] = control;
    BOOL changed = NO;
    for (NSMutableDictionary *control in controls) {
        NSString *name = [control isKindOfClass:NSMutableDictionary.class] ? CLPad(control) : nil;
        BOOL left = [name isEqualToString:@"LB"];
        if (!left && ![name isEqualToString:@"RB"]) continue;
        double x = [control[@"nx"] doubleValue], y = [control[@"ny"] doubleValue];
        if (y < 0.88 || (left ? x < 0.25 || x > 0.48 : x < 0.52 || x > 0.75) || ![places[name][@"face"][@"text"] isEqual:[control[@"face"] isKindOfClass:NSDictionary.class] ? control[@"face"][@"text"] : nil]) continue;
        for (NSString *part in @[@"nx", @"ny", @"scale"]) control[part] = places[name][part];
        changed = YES;
    }
    return changed;
}

// Whether Legends' entry changed
static BOOL CLUpdateLegends(NSMutableDictionary *entry, UIWindow *window) {
    if ([entry[@"steamAppID"] intValue] != 1928870) return NO;
    BOOL first = entry[@"controls"] == nil;
    if (!first && !CLUntouched(entry[@"controls"])) return NO;
    entry[@"controls"] = CLLayout(window.bounds.size, window.safeAreaInsets);
    [entry removeObjectForKey:@"controlLayout"];
    if (first) entry[@"touchControls"] = @(GCController.controllers.count == 0);
    return YES;
}

// The sticks work in an area, as in most phone games: the ring comes to wherever the thumb lands and follows it. Buttons
// in the area keep their own touches. Left and right 40 % of the screen, its lower 60 %; the middle stays for taps.
static BOOL CLAddStickAreas(NSArray *controls) {
    const double width = 0.4, height = 0.6;
    BOOL changed = NO;
    if (![controls isKindOfClass:NSArray.class]) return NO;
    for (NSMutableDictionary *control in controls) {
        NSString *name = [control isKindOfClass:NSDictionary.class] ? CLPad(control) : nil;
        BOOL left = [name isEqualToString:@"LS"];
        if ((!left && ![name isEqualToString:@"RS"]) || control[@"zone"]) continue;
        double x = [control[@"nx"] doubleValue], y = [control[@"ny"] doubleValue];
        // A stick the player keeps somewhere else stays as it is
        if (y < 1 - height || (left ? x > width : x < 1 - width)) continue;
        control[@"zone"] = @{@"w": @(width), @"h": @(height), @"follow": @YES,
                             @"ox": @((left ? width / 2 : 1 - width / 2) - x), @"oy": @(1 - height / 2 - y)};
        changed = YES;
    }
    return changed;
}

// Legends at the screen's every pixel keeps the M1's graphics chip 97-100 % busy at 22-24 FPS. Once, it gets the engine's
// default size (1152 x 800 on an iPad Air), which MetalFX enlarges to the screen. A size chosen after that stays.
static BOOL CLLowerResolution(NSMutableDictionary *entry) {
    int game = [entry[@"steamAppID"] intValue];
    if (game != 1928870 && game != 1672970 && game != 1912410) return NO; // Legends, Dungeons, Dungeons II
    NSString *key = game == 1928870 ? @"crystall.games.legends.resolution" : [NSString stringWithFormat:@"crystall.games.%d.resolution", game];
    if ([NSUserDefaults.standardUserDefaults boolForKey:key]) return NO;
    NSString *resolution = entry[@"resolution"];
    NSArray<NSString *> *size = [resolution isKindOfClass:NSString.class] ? [resolution componentsSeparatedByString:@"x"] : nil;
    if (size.count != 2) return NO;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:key];
    if (size[0].doubleValue * size[1].doubleValue < 1500000) return NO;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    double aspect = MAX(screen.width, screen.height) / MIN(screen.width, screen.height);
    int height = (int)round(sqrt(1280 * 720 / aspect) / 8) * 8;
    entry[@"resolution"] = [NSString stringWithFormat:@"%dx%d", (int)round(height * aspect / 8) * 8, height];
    NSLog(@"[Games] Game %d: %@ instead of %@", game, entry[@"resolution"], resolution);
    return YES;
}

// The PC's own size for a game it starts; the size from before comes back at the next start on this device
static int pcGame;
static NSString *pcSize;

void CrystallWantGameSize(int steamID, int width, int height) {
    pcGame = steamID;
    pcSize = width >= 640 && height >= 360 && width <= 2560 && height <= 1600 ? [NSString stringWithFormat:@"%dx%d", width, height] : nil;
}

static BOOL CLSizeForPC(NSMutableDictionary *entry) {
    int game = [entry[@"steamAppID"] intValue];
    NSString *key = [NSString stringWithFormat:@"crystall.pc.size.%d", game], *now = entry[@"resolution"];
    if (!game || ![now isKindOfClass:NSString.class]) return NO;
    NSUserDefaults *kept = NSUserDefaults.standardUserDefaults;
    NSArray<NSString *> *before = [kept stringArrayForKey:key]; // the size from before and the PC's
    if (before.count == 2) {
        // Changed by the player since: that stays
        if ([now isEqualToString:before[1]]) now = before[0];
        [kept removeObjectForKey:key];
    }
    NSString *next = now;
    if (game == pcGame && pcSize && ![pcSize isEqualToString:now]) {
        next = pcSize;
        [kept setObject:@[now, next] forKey:key];
    }
    if ([next isEqualToString:entry[@"resolution"]]) return NO;
    entry[@"resolution"] = next;
    return YES;
}

void CrystallUpdateGameEntries(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [docs stringByAppendingPathComponent:@"bcd-library.json"];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSMutableDictionary *library = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    if (![library isKindOfClass:NSDictionary.class] || [library[@"version"] intValue] != 1
        || ![library[@"entries"] isKindOfClass:NSArray.class]) return;
    UIWindow *window;
    for (UIWindow *one in UIApplication.sharedApplication.windows) {
        if (!window || one.isKeyWindow) window = one;
    }
    if (window.bounds.size.width <= 0) return;
    BOOL changed = NO;
    // Once for each game, so an area the player removes stays removed
    NSString *areasKey = @"crystall.games.stickareas";
    NSMutableArray *areas = [NSUserDefaults.standardUserDefaults arrayForKey:areasKey].mutableCopy ?: [NSMutableArray new];
    for (NSMutableDictionary *entry in library[@"entries"]) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        if (CLLowerResolution(entry)) changed = YES;
        if (CLSizeForPC(entry)) changed = YES;
        if (CLMoveBarButtons(entry, window.bounds.size, window.safeAreaInsets)) changed = YES;
        NSString *game = entry[@"id"];
        if (![game isKindOfClass:NSString.class] || [areas containsObject:game]) continue;
        if (CLUpdateLegends(entry, window)) changed = YES;
        if (CLAddStickAreas(entry[@"controls"])) {
            changed = YES;
            [areas addObject:game];
        }
    }
    if (!changed) return;
    data = [NSJSONSerialization dataWithJSONObject:library options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    if (![data writeToFile:path atomically:YES]) return;
    [NSUserDefaults.standardUserDefaults setObject:areas forKey:areasKey];
    NSLog(@"[Games] The games' entries are up to date");
}
