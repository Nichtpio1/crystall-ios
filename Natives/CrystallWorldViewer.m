#import <GameController/GameController.h>
#import <CommonCrypto/CommonDigest.h>
#import <WebKit/WebKit.h>
#import "authenticator/BaseAuthenticator.h"
#import "CrystallMod.h"
#import "CrystallQuickInstall.h"
#import "CrystallServers.h"
#import "CrystallShortcuts.h"
#import "CrystallWorldViewer.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"
#import "worldfix.h"

// Implemented in CrystallShortcuts.m
@interface CrystallShortcuts (WorldViewer)
+ (NSString *)gameDirForProfile:(NSDictionary *)profile;
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile;
@end

static NSString *const CWScheme = @"crystall-world";

#pragma mark - Files for the page

// Answers crystall-world://app/...: the page's own files, and under api/ the worlds and the game's jar
@interface CrystallWorldFiles : NSObject <WKURLSchemeHandler>
@property(nonatomic) NSArray<NSDictionary *> *worlds; // {name, path, version, group, date, icon}, Classic also {file}, servers {server, size}
@property(nonatomic) NSMutableDictionary<NSString *, NSDictionary *> *single; // The small files of an Alpha dimension: {region: {chunk: path}}
@property(nonatomic) NSMutableSet<NSValue *> *running;
@property(nonatomic) dispatch_queue_t queue;
@end

@implementation CrystallWorldFiles

- (instancetype)init {
    self = [super init];
    self.running = [NSMutableSet new];
    self.single = [NSMutableDictionary new];
    self.queue = dispatch_queue_create("crystall.worldviewer", DISPATCH_QUEUE_CONCURRENT);
    NSMutableArray *worlds = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet new];
    NSDictionary *profiles = PLProfiles.current.profiles;
    for (NSString *key in profiles) {
        NSDictionary *profile = profiles[key];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        NSString *game = [CrystallShortcuts gameDirForProfile:profile], *saves = [game stringByAppendingPathComponent:@"saves"];
        // Classic had one level per game folder, Indev saved a file wherever one liked
        for (NSString *folder in @[game, saves]) {
            for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]) {
                BOOL indev = [file.pathExtension.lowercaseString isEqualToString:@"mclevel"];
                if (!indev && !(folder == game && [file isEqualToString:@"level.dat"])) continue;
                NSString *path = [folder stringByAppendingPathComponent:file];
                if ([seen containsObject:path]) continue;
                [seen addObject:path];
                NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
                [worlds addObject:@{@"name": indev ? file.stringByDeletingPathExtension : key, @"path": folder, @"file": file, @"group": key, @"version": @"",
                    @"date": attributes.fileModificationDate ?: NSDate.distantPast, @"icon": @NO}];
            }
        }
        for (NSDictionary *world in [CrystallShortcuts worldsForProfile:profile]) {
            NSString *path = [saves stringByAppendingPathComponent:world[@"folder"]];
            // Instances may share one folder
            if ([seen containsObject:path]) continue;
            [seen addObject:path];
            [worlds addObject:@{@"name": world[@"folder"], @"path": path, @"group": key, @"date": world[@"date"],
                @"version": [profile[@"lastVersionId"] isKindOfClass:NSString.class] ? profile[@"lastVersionId"] : @"",
                @"icon": @([NSFileManager.defaultManager fileExistsAtPath:world[@"icon"]])}];
        }
        [self addServersIn:[game stringByAppendingPathComponent:@".bobby"] of:profile named:key to:worlds seen:seen];
    }
    [worlds sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    self.worlds = worlds;
    return self;
}

// What the mod Bobby kept of the servers one played on: .bobby/<server>/<number>/<namespace>/<dimension>/r.0.0.mca
- (void)addServersIn:(NSString *)root of:(NSDictionary *)profile named:(NSString *)key to:(NSMutableArray *)worlds seen:(NSMutableSet *)seen {
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([seen containsObject:root]) return;
    [seen addObject:root];
    NSArray<NSDictionary *> *known = nil;
    for (NSString *server in [fm contentsOfDirectoryAtPath:root error:nil]) {
        NSString *folder = [root stringByAppendingPathComponent:server];
        for (NSString *seed in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            NSString *path = [folder stringByAppendingPathComponent:seed];
            unsigned long long size = 0;
            NSDate *date = NSDate.distantPast;
            for (NSString *file in [fm enumeratorAtPath:path]) {
                if (![file hasSuffix:@".mca"]) continue;
                NSDictionary *attributes = [fm attributesOfItemAtPath:[path stringByAppendingPathComponent:file] error:nil];
                if (attributes.fileSize <= 8192) continue;
                size += attributes.fileSize;
                if (attributes.fileModificationDate) date = [date laterDate:attributes.fileModificationDate];
            }
            if (!size) continue;
            // Its folder names have _ for the : of a port
            NSString *address = server.stringByRemovingPercentEncoding ?: server;
            if ([server isEqualToString:@"unknown"]) {
                for (NSDictionary *join in [NSUserDefaults.standardUserDefaults arrayForKey:@"crystall.joined"]) {
                    if ([join[@"at"] compare:date] == NSOrderedAscending) address = join[@"address"];
                }
            }
            NSRange port = [address rangeOfString:@"_[0-9]+$" options:NSRegularExpressionSearch];
            if (port.location != NSNotFound) address = [address stringByReplacingCharactersInRange:NSMakeRange(port.location, 1) withString:@":"];
            if ([address hasSuffix:@":25565"]) address = [address substringToIndex:address.length - 6];
            NSString *name = address;
            if (!known) known = [CrystallServers list];
            for (NSDictionary *one in known) {
                NSString *other = [one[@"address"] lowercaseString];
                if ([other hasSuffix:@":25565"]) other = [other substringToIndex:other.length - 6];
                if ([other isEqualToString:address.lowercaseString]) name = one[@"name"];
            }
            [worlds addObject:@{@"name": name, @"path": path, @"group": key, @"date": date, @"icon": @NO, @"server": address, @"size": @(size),
                @"version": [profile[@"lastVersionId"] isKindOfClass:NSString.class] ? profile[@"lastVersionId"] : @""}];
        }
    }
}

// Where the region files of a dimension are
static NSString *CWRegions(NSDictionary *world, NSString *dimension) {
    if (!world[@"server"]) return [[world[@"path"] stringByAppendingPathComponent:dimension] stringByAppendingPathComponent:@"region"];
    NSString *folder = @{@"": @"minecraft/overworld", @"DIM-1": @"minecraft/the_nether", @"DIM1": @"minecraft/the_end"}[dimension];
    if (!folder && [dimension hasPrefix:@"dimensions/"]) folder = [dimension substringFromIndex:11];
    return folder ? [world[@"path"] stringByAppendingPathComponent:folder] : nil;
}

// The game version in an id, as one number (1.21.11: 1021011); 0 when there is none. Loaders put their own version
// in there too: "fabric-loader-0.17.3-1.21.11", "1.21.4-forge-54.0.1", and "neoforge-21.4.100" only means 1.21.4.
static NSInteger CWVersionNumber(NSString *name) {
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"(\\d+)\\.(\\d+)(?:\\.(\\d+))?" options:0 error:nil];
    BOOL neo = [name.lowercaseString hasPrefix:@"neoforge"];
    for (NSTextCheckingResult *match in [pattern matchesInString:name options:0 range:NSMakeRange(0, name.length)]) {
        NSInteger part[3] = {0};
        for (NSUInteger i = 0; i < 3; i++) {
            NSRange range = [match rangeAtIndex:i + 1];
            if (range.location != NSNotFound) part[i] = MIN(999, [name substringWithRange:range].integerValue);
        }
        if (neo && part[0] >= 20 && part[0] < 26) return 1000000 + part[0] * 1000 + part[1];
        // 1.7 to 1.21, then the versions named after the year: 26.1 and up
        if ((part[0] == 1 && part[1] >= 7) || (part[0] >= 26 && part[0] < 45)) return part[0] * 1000000 + part[1] * 1000 + (neo ? 0 : part[2]);
    }
    return 0;
}

// Blocks and textures come from a game jar: the one of the world's instance, else the newest on the device.
// Before 1.13 the jar describes blocks in another way.
- (NSString *)jarForWorld:(NSDictionary *)world {
    NSString *versions = [NSString stringWithFormat:@"%s/versions", getenv("GAME_DIR")];
    NSString *best = nil;
    NSInteger bestNumber = 0, own = CWVersionNumber(world[@"version"] ?: @"");
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:versions error:nil]) {
        NSString *jar = [NSString stringWithFormat:@"%@/%@/%@.jar", versions, name, name];
        NSInteger number = CWVersionNumber(name);
        if (number < 1013000 || [NSFileManager.defaultManager attributesOfItemAtPath:jar error:nil].fileSize < 1000000) continue;
        if (number == own) return jar;
        if (number > bestNumber) {
            best = jar;
            bestNumber = number;
        }
    }
    // The one fetched for this page
    if (!best && [NSFileManager.defaultManager fileExistsAtPath:self.fetchedJar]) return self.fetchedJar;
    return best;
}

- (NSString *)fetchedJar {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"worldview-1.21.11.jar"];
}

// Whether the game may be downloaded: the same rule as for playing it
- (BOOL)mayFetch {
    return BaseAuthenticator.mayPlay;
}

static NSData *CWDownload(NSString *address) {
    NSURL *url = [address isKindOfClass:NSString.class] ? [NSURL URLWithString:address] : nil;
    if (![url.scheme isEqualToString:@"https"]) return nil;
    __block NSData *result = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && ((NSHTTPURLResponse *)response).statusCode == 200) result = data;
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return result;
}

static NSDictionary *CWDictionary(NSData *data) {
    id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [object isKindOfClass:NSDictionary.class] ? object : nil;
}

// Someone who only plays old versions has no jar that describes its blocks: Mojang's own for 1.21.11
- (void)fetchJar {
    if (!self.mayFetch) return;
    NSDictionary *list = CWDictionary(CWDownload(@"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"));
    NSString *address = nil;
    for (NSDictionary *version in list[@"versions"]) if ([version[@"id"] isEqual:@"1.21.11"]) address = version[@"url"];
    NSDictionary *client = CWDictionary(CWDownload(address))[@"downloads"][@"client"];
    NSData *jar = CWDownload(client[@"url"]);
    if (!jar) return;
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(jar.bytes, (CC_LONG)jar.length, digest);
    NSMutableString *hex = [NSMutableString new];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    if ([hex isEqual:client[@"sha1"]]) [jar writeToFile:self.fetchedJar atomically:YES];
}

- (NSData *)json:(id)object {
    return [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
}

- (NSDictionary *)worldFrom:(NSDictionary<NSString *, NSString *> *)query {
    NSInteger index = query[@"w"] ? query[@"w"].integerValue : -1;
    return index >= 0 && index < (NSInteger)self.worlds.count ? self.worlds[index] : nil;
}

- (NSData *)worldList {
    NSMutableArray *list = [NSMutableArray new];
    [self.worlds enumerateObjectsUsingBlock:^(NSDictionary *world, NSUInteger i, BOOL *stop) {
        [list addObject:@{@"id": @(i).stringValue, @"name": world[@"name"], @"group": world[@"group"], @"icon": world[@"icon"],
                          @"date": @([world[@"date"] timeIntervalSince1970] * 1000), @"file": world[@"file"] ?: @"",
                          @"server": world[@"server"] ?: @"", @"size": world[@"size"] ?: @0, @"pic": (world[@"server"] ? [CrystallServers iconOf:world[@"server"]] : nil) ?: @""}];
    }];
    return [self json:@{@"lang": currentLanguageCode(), @"worlds": list, @"keep": [CrystallWorldViewer keepsServers]}];
}

// Alpha and Infdev kept every chunk in a file of its own: 1a/2/c.-q.1u.dat, all numbers with 36 digits
- (NSDictionary<NSString *, NSDictionary *> *)singleChunksIn:(NSString *)folder {
    @synchronized (self.single) {
        if (self.single[folder]) return self.single[folder];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSMutableDictionary<NSString *, NSMutableDictionary *> *found = [NSMutableDictionary new];
        for (NSString *a in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            if (a.length > 2) continue;
            for (NSString *b in [fm contentsOfDirectoryAtPath:[folder stringByAppendingPathComponent:a] error:nil]) {
                if (b.length > 2) continue;
                NSString *inner = [[folder stringByAppendingPathComponent:a] stringByAppendingPathComponent:b];
                for (NSString *file in [fm contentsOfDirectoryAtPath:inner error:nil]) {
                    NSArray<NSString *> *part = [file componentsSeparatedByString:@"."];
                    if (part.count != 4 || ![part[0] isEqualToString:@"c"] || ![part[3] isEqualToString:@"dat"]) continue;
                    long x = strtol(part[1].UTF8String, NULL, 36), z = strtol(part[2].UTF8String, NULL, 36);
                    NSString *region = [NSString stringWithFormat:@"r.%ld.%ld.single", x >> 5, z >> 5];
                    if (!found[region]) found[region] = [NSMutableDictionary new];
                    found[region][@((z & 31) << 5 | (x & 31))] = [inner stringByAppendingPathComponent:file];
                }
            }
        }
        return self.single[folder] = found;
    }
}

// ... which the page gets as one region file, the way later versions saved them
- (NSData *)regionFrom:(NSDictionary<NSNumber *, NSString *> *)chunks {
    if (!chunks) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:8192];
    for (NSNumber *place in chunks) {
        NSData *chunk = [NSData dataWithContentsOfFile:chunks[place]];
        if (chunk.length < 18) continue;
        NSUInteger at = out.length / 4096, pages = (chunk.length + 5 + 4095) / 4096;
        if (pages > 255) continue;
        uint32_t entry = CFSwapInt32HostToBig((uint32_t)(at << 8 | pages)), size = CFSwapInt32HostToBig((uint32_t)chunk.length + 1);
        [out replaceBytesInRange:NSMakeRange(place.unsignedIntegerValue * 4, 4) withBytes:&entry];
        [out appendBytes:&size length:4];
        [out appendBytes:"\1" length:1];
        [out appendData:chunk];
        out.length = (at + pages) * 4096;
    }
    return out;
}

// The dimensions that have something saved, and their region files
- (NSData *)infoOf:(NSDictionary *)world {
    if (world[@"file"]) return [self json:@{@"dims": @[]}];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL server = world[@"server"] != nil;
    NSString *root = world[@"path"], *more = server ? root : [root stringByAppendingPathComponent:@"dimensions"];
    NSMutableArray *paths = [@[@"", @"DIM-1", @"DIM1"] mutableCopy], *dims = [NSMutableArray new];
    for (NSString *space in [fm contentsOfDirectoryAtPath:more error:nil]) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:[more stringByAppendingPathComponent:space] error:nil]) {
            if (server && [@[@"minecraft/overworld", @"minecraft/the_nether", @"minecraft/the_end"] containsObject:[NSString stringWithFormat:@"%@/%@", space, name]]) continue;
            [paths addObject:[NSString stringWithFormat:@"dimensions/%@/%@", space, name]];
        }
    }
    for (NSString *path in paths) {
        NSString *folder = CWRegions(world, path), *last = nil;
        NSDate *newest = nil;
        NSMutableArray *regions = [NSMutableArray new];
        // .mcr is Beta's; a world that was converted still has them, but plays from the .mca files
        for (NSString *kind in @[@".mca", @".mcr"]) {
            if (regions.count) break;
            for (NSString *file in [fm contentsOfDirectoryAtPath:folder error:nil]) {
                if (![file hasPrefix:@"r."] || ![file hasSuffix:kind]) continue;
                NSDictionary *attributes = [fm attributesOfItemAtPath:[folder stringByAppendingPathComponent:file] error:nil];
                if (attributes.fileSize <= 8192) continue;
                [regions addObject:file];
                NSDate *date = attributes.fileModificationDate;
                if (date && (!newest || [date compare:newest] == NSOrderedDescending)) {
                    newest = date;
                    last = file;
                }
            }
        }
        if (!regions.count && !server && ![path hasPrefix:@"dimensions"]) [regions addObjectsFromArray:[self singleChunksIn:[root stringByAppendingPathComponent:path]].allKeys];
        if (regions.count) [dims addObject:@{@"path": path, @"regions": regions, @"last": last ?: @"", @"date": @(newest.timeIntervalSince1970)}];
    }
    return [self json:@{@"dims": dims}];
}

- (NSData *)answer:(NSURL *)url type:(NSString **)type {
    NSMutableDictionary<NSString *, NSString *> *query = [NSMutableDictionary new];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) query[item.name] = item.value ?: @"";
    NSString *path = url.path;
    if (![path hasPrefix:@"/api/"]) {
        // Only these three, never the rest of the app
        NSString *name = path.lastPathComponent;
        if (![@[@"worldview.html", @"worldview.js", @"worldview-worker.js", @"worldmake.js"] containsObject:name]) return nil;
        *type = [name hasSuffix:@".html"] ? @"text/html" : @"text/javascript";
        return [NSData dataWithContentsOfURL:[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:name]];
    }
    NSString *what = [path substringFromIndex:5];
    *type = @"application/json";
    if ([what isEqualToString:@"worlds"]) return [self worldList];
    NSDictionary *world = [self worldFrom:query];
    if (!world) return nil;
    if ([what isEqualToString:@"info"]) return [self infoOf:world];
    if ([what isEqualToString:@"jar"]) {
        NSString *jar = [self jarForWorld:world];
        if (!jar && query[@"get"]) {
            [self fetchJar];
            jar = [self jarForWorld:world];
        }
        unsigned long long size = jar ? [NSFileManager.defaultManager attributesOfItemAtPath:jar error:nil].fileSize : 0;
        if (!query[@"at"]) return [self json:@{@"size": @(size), @"key": jar.lastPathComponent ?: @"", @"fetch": self.mayFetch ? @YES : @NO}];
        long long at = query[@"at"].longLongValue, n = query[@"n"].longLongValue;
        if (!jar || at < 0 || n < 0 || at > (long long)size) return nil;
        *type = @"application/octet-stream";
        NSData *data = [NSData dataWithContentsOfFile:jar options:NSDataReadingMappedIfSafe error:nil];
        return data ? [data subdataWithRange:NSMakeRange((NSUInteger)at, (NSUInteger)MIN(n, (long long)data.length - at))] : nil;
    }
    if ([what isEqualToString:@"file"]) {
        *type = @"application/octet-stream";
        // Stays inside the world's folder
        if ([query[@"p"].pathComponents containsObject:@".."] || query[@"p"].length == 0) return nil;
        if (world[@"file"] && ![query[@"p"] isEqualToString:world[@"file"]]) return nil;
        if ([query[@"p"] hasSuffix:@".single"]) {
            NSString *folder = query[@"p"].stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            return [self regionFrom:[self singleChunksIn:[world[@"path"] stringByAppendingPathComponent:folder]][query[@"p"].lastPathComponent]];
        }
        NSString *file = [world[@"path"] stringByAppendingPathComponent:query[@"p"]];
        if (world[@"server"]) {
            // The page asks for region/r.0.0.mca as in a world
            NSString *folder = query[@"p"].stringByDeletingLastPathComponent;
            if (![folder.lastPathComponent isEqualToString:@"region"]) return nil;
            file = [CWRegions(world, folder.stringByDeletingLastPathComponent) stringByAppendingPathComponent:query[@"p"].lastPathComponent];
            if (!file) return nil;
        }
        return [NSData dataWithContentsOfFile:file options:NSDataReadingMappedIfSafe error:nil];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task {
    NSValue *key = [NSValue valueWithNonretainedObject:task];
    [self.running addObject:key];
    NSURL *url = task.request.URL;
    dispatch_async(self.queue, ^{
        NSString *type = nil;
        NSData *data = [self answer:url type:&type];
        dispatch_async(dispatch_get_main_queue(), ^{
            // A task that was stopped must not be touched any more
            if (![self.running containsObject:key]) return;
            [self.running removeObject:key];
            NSDictionary *headers = @{@"Content-Type": [type hasPrefix:@"text/"] ? [type stringByAppendingString:@"; charset=utf-8"] : type ?: @"text/plain",
                                      @"Content-Length": @(data.length).stringValue, @"Cache-Control": @"no-store"};
            [task didReceiveResponse:[[NSHTTPURLResponse alloc] initWithURL:url statusCode:data ? 200 : 404 HTTPVersion:@"HTTP/1.1" headerFields:headers]];
            [task didReceiveData:data ?: NSData.data];
            [task didFinish];
        });
    });
}

- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {
    [self.running removeObject:[NSValue valueWithNonretainedObject:task]];
}

@end

#pragma mark - The screen

@interface CWMessageProxy : NSObject <WKScriptMessageHandler>
@property(nonatomic, weak) id<WKScriptMessageHandler> target;
@end
@implementation CWMessageProxy
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface CrystallWorldViewer () <WKScriptMessageHandler, WKNavigationDelegate>
@property(nonatomic) WKWebView *web;
@property(nonatomic) CrystallWorldFiles *files;
@property(nonatomic) CADisplayLink *link;
@property(nonatomic, copy) NSString *lastPad;
@property(nonatomic) BOOL padReady;
@property(nonatomic) NSInteger restarts;
@end

@implementation CrystallWorldViewer

+ (void)presentFrom:(UIViewController *)presenter {
    CrystallWorldViewer *viewer = [CrystallWorldViewer new];
    viewer.modalPresentationStyle = UIModalPresentationFullScreen;
    viewer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [presenter presentViewController:viewer animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.05 green:0.04 blue:0.08 alpha:1];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    self.files = [CrystallWorldFiles new];
    [config setURLSchemeHandler:self.files forURLScheme:CWScheme];
    CWMessageProxy *proxy = [CWMessageProxy new];
    proxy.target = self;
    [config.userContentController addScriptMessageHandler:proxy name:@"crystall"];
    self.web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
    self.web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.web.navigationDelegate = self;
    self.web.opaque = NO;
    self.web.backgroundColor = self.view.backgroundColor;
    self.web.scrollView.scrollEnabled = NO;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.web];
    [self open];
}

- (void)open {
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[CWScheme stringByAppendingString:@"://app/worldview.html"]]]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.link invalidate];
    self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(readPad)];
    [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.link invalidate];
    self.link = nil;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

// The controller goes to the page from here: Crystall's own navigation polls it, and rests while this screen is open
- (void)readPad {
    float axes[4] = {0};
    float buttons[16] = {0};
    BOOL any = NO;
    for (GCController *controller in GCController.controllers) {
        GCExtendedGamepad *pad = controller.extendedGamepad;
        if (!pad) continue;
        any = YES;
        float now[4] = {pad.leftThumbstick.xAxis.value, -pad.leftThumbstick.yAxis.value, pad.rightThumbstick.xAxis.value, -pad.rightThumbstick.yAxis.value};
        for (int i = 0; i < 4; i++) if (fabsf(now[i]) > fabsf(axes[i])) axes[i] = now[i];
        // The order of the web's standard gamepad
        float b[16] = {pad.buttonA.value, pad.buttonB.value, pad.buttonX.value, pad.buttonY.value, pad.leftShoulder.value, pad.rightShoulder.value,
            pad.leftTrigger.value, pad.rightTrigger.value, pad.buttonOptions.value, pad.buttonMenu.value, 0, 0,
            pad.dpad.up.value, pad.dpad.down.value, pad.dpad.left.value, pad.dpad.right.value};
        for (int i = 0; i < 16; i++) buttons[i] = MAX(buttons[i], b[i]);
    }
    if (!self.padReady || (!any && !self.lastPad)) return;
    NSMutableString *text = [NSMutableString stringWithString:@"[["];
    for (int i = 0; i < 4; i++) [text appendFormat:@"%s%.2f", i ? "," : "", axes[i]];
    [text appendString:@"],["];
    for (int i = 0; i < 16; i++) [text appendFormat:@"%s%.2f", i ? "," : "", buttons[i]];
    [text appendString:@"]]"];
    if (!any) text = [@"null" mutableCopy];
    if ([text isEqualToString:self.lastPad]) return;
    self.lastPad = any ? text : nil;
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"window.worldview&&worldview.pad(%@)", text] completionHandler:nil];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.padReady = YES;
    self.lastPad = nil;
}

// iOS ended the page (out of memory, say): once more from the start, but not over and over
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    self.padReady = NO;
    if (self.restarts++ < 2) [self open];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    decide([action.request.URL.scheme isEqualToString:CWScheme] ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : nil;
    NSString *action = body[@"action"];
    if ([action isEqual:@"close"]) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else if ([action isEqual:@"keepServers"]) {
        [self keepServers];
    } else if ([action isEqual:@"forgetServer"] && [body[@"world"] isKindOfClass:NSString.class]) {
        [self forgetServer:body[@"world"]];
    } else if ([action isEqual:@"makeWorld"]) {
        [self makeWorld:body];
    } else if ([action isEqual:@"photo"] && [body[@"data"] isKindOfClass:NSString.class]) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:body[@"data"] options:0];
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (image) UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:savedWithError:context:), NULL);
        else [self photoSaved:NO];
    }
}

#pragma mark - Servers

static BOOL fetchingBobby;

// Whether the chosen profile keeps what one sees on servers. That is done by the mod Bobby (github.com/Johni0702/bobby).
+ (NSDictionary *)keepsServers {
    NSDictionary *target = [CrystallQuickInstall targetOfSelectedProfile];
    BOOL there = NO;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[CrystallQuickInstall.gameFolder stringByAppendingPathComponent:@"mods"] error:nil]) {
        NSString *lower = file.lowercaseString;
        if ([lower hasPrefix:@"bobby"] && [lower hasSuffix:@".jar"]) there = YES;
    }
    if ([CrystallMod isOnFor:(NSDictionary *)PLProfiles.current.selectedProfile] && [CrystallMod pathForMinecraft:target[@"mc"] loader:target[@"loader"]]) there = YES; // Bobby is inside
    BOOL can = [@[@"fabric", @"quilt"] containsObject:target[@"loader"] ?: @""];
    return @{@"state": there ? @"on" : fetchingBobby ? @"busy" : can ? @"off" : @"no", @"profile": PLProfiles.current.selectedProfileName ?: @""};
}

- (void)keepServers {
    if (fetchingBobby) return;
    fetchingBobby = YES;
    [CrystallQuickInstall installMods:@[@"bobby"] done:^(NSArray<NSString *> *failed, NSString *error) {
        fetchingBobby = NO;
        NSMutableDictionary *state = [CrystallWorldViewer keepsServers].mutableCopy;
        if (failed.count) state[@"error"] = error ?: @"";
        NSString *text = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:state options:0 error:nil] encoding:NSUTF8StringEncoding];
        [self.web evaluateJavaScript:[NSString stringWithFormat:@"worldview.keeps(%@)", text] completionHandler:nil];
    }];
}

// A world in the saves of the profile that was on the server: the page's level.dat, and the kept region files as they are
- (void)makeWorld:(NSDictionary *)body {
    NSString *number = [body[@"world"] isKindOfClass:NSString.class] ? body[@"world"] : @"";
    NSDictionary *world = [self.files worldFrom:@{@"w": number}];
    NSData *level = [body[@"level"] isKindOfClass:NSString.class] ? [[NSData alloc] initWithBase64EncodedString:body[@"level"] options:0] : nil;
    NSString *name = [body[@"name"] isKindOfClass:NSString.class] ? body[@"name"] : @"";
    NSArray *dims = [body[@"dims"] isKindOfClass:NSArray.class] ? body[@"dims"] : @[];
    // <game folder>/.bobby/<server>/<number>
    NSString *game = [[world[@"path"] stringByDeletingLastPathComponent] stringByDeletingLastPathComponent].stringByDeletingLastPathComponent;
    NSString *profile = [PLProfiles.current.profiles[world[@"group"] ?: @""] objectForKey:@"name"] ?: world[@"group"] ?: @"";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSError *error = nil;
        NSString *safe = [[name componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|."]] componentsJoinedByString:@"_"];
        if (!safe.length) safe = @"Server";
        NSString *saves = [game stringByAppendingPathComponent:@"saves"], *folder = safe;
        for (int n = 2; [fm fileExistsAtPath:[saves stringByAppendingPathComponent:folder]]; n++) folder = [NSString stringWithFormat:@"%@ %d", safe, n];
        // Put together under a name the game does not look at, so that half a world is never opened
        NSString *made = [saves stringByAppendingPathComponent:folder], *half = [game stringByAppendingPathComponent:@".crystall-world"];
        [fm removeItemAtPath:half error:nil];
        BOOL good = world[@"server"] && level.length && [fm createDirectoryAtPath:half withIntermediateDirectories:YES attributes:nil error:&error];
        NSUInteger copied = 0;
        for (NSDictionary *dim in dims) {
            if (!good || ![dim isKindOfClass:NSDictionary.class]) break;
            NSString *from = [dim[@"from"] isKindOfClass:NSString.class] ? dim[@"from"] : @"..", *to = dim[@"to"];
            if ([from.pathComponents containsObject:@".."] || ![@[@"", @"DIM-1", @"DIM1"] containsObject:to]) continue;
            NSString *source = CWRegions(world, from), *target = [[half stringByAppendingPathComponent:to] stringByAppendingPathComponent:@"region"];
            if (!source) continue;
            good = [fm createDirectoryAtPath:target withIntermediateDirectories:YES attributes:nil error:&error];
            for (NSString *file in [fm contentsOfDirectoryAtPath:source error:nil]) {
                if (!good || !([file hasSuffix:@".mca"] || [file hasSuffix:@".mcc"])) continue;
                NSString *old = [source stringByAppendingPathComponent:file], *new = [target stringByAppendingPathComponent:file];
                if ([file hasSuffix:@".mcc"]) good = [fm copyItemAtPath:old toPath:new error:&error];
                else good = crystall_world_region(old.fileSystemRepresentation, new.fileSystemRepresentation) >= 0;
                copied++;
            }
        }
        good = good && copied && [level writeToFile:[half stringByAppendingPathComponent:@"level.dat"] options:NSDataWritingAtomic error:&error]
            && [fm createDirectoryAtPath:saves withIntermediateDirectories:YES attributes:nil error:&error] && [fm moveItemAtPath:half toPath:made error:&error];
        if (!good) {
            NSLog(@"[WorldViewer] No world of %@: %@", world[@"server"], error.localizedDescription);
            [fm removeItemAtPath:half error:nil];
        }
        NSArray *answer = @[good ? @YES : @NO, good ? folder : error.localizedDescription ?: @"-", profile];
        NSString *text = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:answer options:0 error:nil] encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.web evaluateJavaScript:[NSString stringWithFormat:@"worldview.made.apply(null, %@)", text] completionHandler:nil];
        });
    });
}

// Deletes what was kept of a server
- (void)forgetServer:(NSString *)number {
    NSDictionary *world = [self.files worldFrom:@{@"w": number}];
    if (!world[@"server"]) return;
    NSError *error;
    BOOL gone = [NSFileManager.defaultManager removeItemAtPath:world[@"path"] error:&error];
    if (!gone) NSLog(@"[WorldViewer] %@ was not deleted: %@", world[@"server"], error.localizedDescription);
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"worldview.forgot('%ld', %@)", (long)number.integerValue, gone ? @"true" : @"false"] completionHandler:nil];
}

- (void)image:(UIImage *)image savedWithError:(NSError *)error context:(void *)context {
    if (error) NSLog(@"[WorldViewer] The photo was not saved: %@", error.localizedDescription);
    [self photoSaved:error == nil];
}

- (void)photoSaved:(BOOL)saved {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.web evaluateJavaScript:saved ? @"worldview.saved(true)" : @"worldview.saved(false)" completionHandler:nil];
    });
}

@end
