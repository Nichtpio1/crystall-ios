#include <CommonCrypto/CommonDigest.h>
#import <WebKit/WebKit.h>
#import "CrystallLoadingView.h"
#import "CrystallMod.h"
#import "LauncherSplitViewController.h"
#import "installer/OptiFineInstallViewController.h"
#import "installer/modpack/ModrinthAPI.h"
#import "ContentBrowserViewController.h"
#import "CrystallFocusStyle.h"
#import "FolderBrowserViewController.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "UIKit+hook.h"
#import "UnzipKit.h"
#import "utils.h"

// The CurseForge API only answers with a personal key. The user makes one on
// console.curseforge.com and pastes it into the page; it stays on the device.
static NSString *const CBCurseForgeKeyDefault = @"crystall.curseforgeKey";
// What the browser installed into a profile, so it can show "Installed" and offer updates
static NSString *const CBIndexFileName = @".crystall-content.json";

typedef void (^CBReply)(id result, NSString *error);

static NSString *CBString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSDictionary *CBDict(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static id CBScalar(id value) {
    return ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) ? value : @"";
}

// A single file or folder name that cannot leave its folder
static BOOL CBIsSafeName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length == 0 || name.length > 255) return NO;
    if ([name hasPrefix:@"."]) return NO;
    if ([name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:"]].location != NSNotFound) return NO;
    if ([name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return NO;
    return YES;
}

static BOOL CBHostIsUnder(NSURL *url, NSArray<NSString *> *domains) {
    if (![url.scheme.lowercaseString isEqualToString:@"https"]) return NO;
    NSString *host = url.host.lowercaseString;
    if (host.length == 0) return NO;
    for (NSString *domain in domains) {
        if ([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    }
    return NO;
}

static BOOL CBIsAllowedDownload(NSURL *url) {
    return CBHostIsUnder(url, @[@"modrinth.com", @"forgecdn.net", @"curseforge.com"]);
}

static NSString *CBSHA1OfFile(NSString *path) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) return nil;
    CC_SHA1_CTX context;
    CC_SHA1_Init(&context);
    BOOL done = NO;
    while (!done) {
        @autoreleasepool {
            NSData *chunk = [handle readDataOfLength:1 << 20];
            if (chunk.length == 0) {
                done = YES;
            } else {
                CC_SHA1_Update(&context, chunk.bytes, (CC_LONG)chunk.length);
            }
        }
    }
    [handle closeFile];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA1_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

// Turn a world name from a zip into a folder name Minecraft accepts
static NSString *CBFolderName(NSString *name) {
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"];
    NSMutableString *out = [NSMutableString new];
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar c = [name characterAtIndex:i];
        BOOL replace = [bad characterIsMember:c] || [NSCharacterSet.controlCharacterSet characterIsMember:c];
        [out appendString:replace ? @"_" : [NSString stringWithCharacters:&c length:1]];
    }
    NSString *trimmed = [out stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
    if (trimmed.length > 80) trimmed = [trimmed substringToIndex:80];
    return trimmed.length > 0 ? trimmed : @"World";
}

// WKUserContentController keeps its handlers alive; go through a weak link to avoid a cycle.
@interface CrystallBrowseReplyProxy : NSObject<WKScriptMessageHandlerWithReply>
@property(nonatomic, weak) id<WKScriptMessageHandlerWithReply> target;
@end

@implementation CrystallBrowseReplyProxy
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))replyHandler {
    id<WKScriptMessageHandlerWithReply> target = self.target;
    if (target) {
        [target userContentController:controller didReceiveScriptMessage:message replyHandler:replyHandler];
    } else {
        replyHandler(nil, @"closed");
    }
}
@end

@interface ContentBrowserViewController()<WKNavigationDelegate, WKScriptMessageHandlerWithReply>
@property(nonatomic) WKWebView *webView;
@property(nonatomic) NSURLSession *session;
@property(nonatomic) BOOL pageLoaded;
@end

@implementation ContentBrowserViewController

- (id)init {
    self = [super init];
    self.title = localize(@"browse.title", nil);
    return self;
}

- (NSString *)imageName {
    return @"square.grid.2x2";
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sendFocusStyle) name:CrystallFocusStyleChangedNotification object:nil];
    // Same grey as the page, so nothing flashes around it
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    NSURLSessionConfiguration *config = NSURLSessionConfiguration.defaultSessionConfiguration;
    config.timeoutIntervalForRequest = 60;
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1";
    config.HTTPAdditionalHeaders = @{@"User-Agent": [NSString stringWithFormat:@"Crystall-iOS-Launcher/%@", version]};
    self.session = [NSURLSession sessionWithConfiguration:config];

    WKWebViewConfiguration *webConfig = [WKWebViewConfiguration new];
    CrystallBrowseReplyProxy *proxy = [CrystallBrowseReplyProxy new];
    proxy.target = self;
    [webConfig.userContentController addScriptMessageHandlerWithReply:proxy contentWorld:WKContentWorld.pageWorld name:@"crystall"];

    self.webView = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:webConfig];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.navigationDelegate = self;
    self.webView.opaque = NO;
    self.webView.backgroundColor = UIColor.clearColor;
    self.webView.scrollView.backgroundColor = UIColor.clearColor;
    // The page has a sticky search bar; keep it below the navigation bar instead of insetting the content
    self.webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.webView.scrollView.showsHorizontalScrollIndicator = NO;
    self.webView.scrollView.alwaysBounceHorizontal = NO;
    [self.view addSubview:self.webView];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.webView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
    ]];

    NSURL *pageURL = [NSBundle.mainBundle URLForResource:@"browse" withExtension:@"html"];
    if (pageURL) {
        [self.webView loadFileURL:pageURL allowingReadAccessToURL:pageURL.URLByDeletingLastPathComponent];
    }

    self.navigationItem.leftBarButtonItem = [LauncherSplitViewController sidebarItemFor:self.splitViewController];
    self.navigationItem.leftItemsSupplementBackButton = true;
}

// The controller focus ring's colours (Settings > General > Focus ring)
- (void)sendFocusStyle {
    if (!self.pageLoaded) return;
    NSData *json = [NSJSONSerialization dataWithJSONObject:[CrystallFocusStyle webStyle] options:0 error:nil];
    if (!json) return;
    NSString *script = [NSString stringWithFormat:@"window.CrystallRing && CrystallRing.style(%@);", [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    [self.webView evaluateJavaScript:script completionHandler:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Profiles may have changed while the page was hidden
    if (self.pageLoaded) {
        [self.webView evaluateJavaScript:@"window.CrystallBrowse && window.CrystallBrowse.refresh();" completionHandler:nil];
    }
}

- (void)dealloc {
    [self.session finishTasksAndInvalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - Messages from the page

- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))replyHandler {
    CBReply reply = ^(id result, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                replyHandler(nil, error);
            } else {
                replyHandler(result ?: NSNull.null, nil);
            }
        });
    };
    // Only the bundled page may use the bridge
    if (!message.frameInfo.isMainFrame || !self.webView.URL.isFileURL) {
        reply(nil, @"not allowed");
        return;
    }
    NSDictionary *body = CBDict(message.body);
    NSString *action = CBString(body[@"action"]);

    if ([action isEqualToString:@"init"]) {
        reply([self pageData], nil);
    } else if ([action isEqualToString:@"request"]) {
        [self request:body reply:reply];
    } else if ([action isEqualToString:@"setKey"]) {
        NSString *key = [CBString(body[@"key"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (key.length > 0 && key.length < 256) {
            [NSUserDefaults.standardUserDefaults setObject:key forKey:CBCurseForgeKeyDefault];
        } else {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:CBCurseForgeKeyDefault];
        }
        reply(@{@"ok": @YES}, nil);
    } else if ([action isEqualToString:@"installed"]) {
        reply([self installedForProfile:CBString(body[@"profile"])], nil);
    } else if ([action isEqualToString:@"install"]) {
        [self install:body reply:reply];
    } else if ([action isEqualToString:@"remove"]) {
        [self remove:body reply:reply];
    } else if ([action isEqualToString:@"modList"]) {
        [self modList:CBString(body[@"profile"]) reply:reply];
    } else if ([action isEqualToString:@"switchMods"]) {
        reply(@{@"ok": @YES}, [self switchMods:body[@"files"] on:[CBScalar(body[@"on"]) boolValue] profile:CBString(body[@"profile"])]);
    } else if ([action isEqualToString:@"removeMod"]) {
        reply(@{@"ok": @YES}, [self removeMod:CBString(body[@"file"]) profile:CBString(body[@"profile"])]);
    } else if ([action isEqualToString:@"worlds"]) {
        reply([self worldsForProfile:CBString(body[@"profile"])], nil);
    } else if ([action isEqualToString:@"openFolder"]) {
        [self openFolder:body];
        reply(@{@"ok": @YES}, nil);
    } else if ([action isEqualToString:@"optifine"]) {
        OptiFineInstallViewController *page = [OptiFineInstallViewController new];
        page.minecraft = CBString(body[@"minecraft"]);
        [self presentViewController:[[UINavigationController alloc] initWithRootViewController:page] animated:YES completion:nil];
        reply(@{@"ok": @YES}, nil);
    } else if ([action isEqualToString:@"crystallMod"]) {
        reply(@{@"ok": @([CrystallMod switch:[CBScalar(body[@"on"]) boolValue] forProfile:CBString(body[@"profile"])])}, nil);
    } else if ([action isEqualToString:@"openURL"]) {
        NSURL *url = [NSURL URLWithString:CBString(body[@"url"]) ?: @""];
        NSString *scheme = url.scheme.lowercaseString;
        if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) {
            openLink(self, url);
        }
        reply(@{@"ok": @YES}, nil);
    } else if ([action isEqualToString:@"installModpack"]) {
        [self installModpack:body reply:reply];
    } else {
        reply(nil, @"unknown action");
    }
}

#pragma mark - Profiles

- (NSString *)defaultProfileIcon {
    static NSString *icon;
    if (!icon) {
        UIImage *image = CrystallCrystalIcon(64);
        NSData *png = image ? UIImagePNGRepresentation(image) : nil;
        icon = png ? [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]] : @"";
    }
    return icon;
}

// inheritsFrom and the mod loader, read from the installed version file
- (NSDictionary *)versionInfo:(NSString *)versionId {
    if (!CBIsSafeName(versionId)) return @{};
    NSString *path = [NSString stringWithFormat:@"%s/versions/%@/%@.json", getenv("GAME_DIR"), versionId, versionId];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return @{};
    NSMutableDictionary *info = [NSMutableDictionary new];
    NSDictionary *json = CBDict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);
    NSString *inherits = CBString(json[@"inheritsFrom"]);
    if (inherits.length > 0) info[@"inherits"] = inherits;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    if ([text containsString:@"org.quiltmc:quilt-loader"]) {
        info[@"loader"] = @"quilt";
    } else if ([text containsString:@"net.fabricmc:fabric-loader"]) {
        info[@"loader"] = @"fabric";
    } else if ([text containsString:@"net.neoforged"]) {
        info[@"loader"] = @"neoforge";
    } else if ([text containsString:@"net.minecraftforge"]) {
        info[@"loader"] = @"forge";
    }
    return info;
}

- (NSDictionary *)pageData {
    NSMutableDictionary *data = [NSMutableDictionary new];
    data[@"lang"] = currentLanguageCode();
    data[@"crystal"] = [self defaultProfileIcon];
    id latest = getPrefObject(@"internal.latest_version");
    if ([latest isKindOfClass:NSDictionary.class] && [NSJSONSerialization isValidJSONObject:latest]) {
        data[@"latest"] = latest;
    }
    data[@"cfKey"] = @([NSUserDefaults.standardUserDefaults stringForKey:CBCurseForgeKeyDefault].length > 0);

    NSDictionary *all = PLProfiles.current.profiles;
    NSMutableArray *profiles = [NSMutableArray new];
    for (NSString *key in all) {
        NSDictionary *profile = CBDict(all[key]);
        if (!profile) continue;
        NSString *name = CBString(profile[@"name"]);
        NSString *version = CBString(profile[@"lastVersionId"]) ?: @"";
        NSString *icon = CBString(profile[@"icon"]);
        NSMutableDictionary *entry = @{
            @"key": key,
            @"name": name.length > 0 ? name : key,
            @"version": version,
            @"icon": [icon hasPrefix:@"data:image"] ? icon : [self defaultProfileIcon]
        }.mutableCopy;
        NSDictionary *info = [self versionInfo:version];
        [entry addEntriesFromDictionary:info];
        if ([CrystallMod pathForMinecraft:info[@"inherits"] loader:info[@"loader"]]) entry[@"crystallMod"] = [CrystallMod isOnFor:profile] ? @"on" : @"off";
        [profiles addObject:entry];
    }
    [profiles sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [(NSString *)a[@"name"] localizedStandardCompare:(NSString *)b[@"name"]];
    }];
    data[@"profiles"] = profiles;
    data[@"selected"] = PLProfiles.current.selectedProfileName ?: @"";
    return data;
}

// Same folder the game runs in (see launchJVM)
- (NSString *)gameDirForProfile:(NSString *)key {
    if (!key) return nil;
    NSMutableDictionary *profile = PLProfiles.current.profiles[key];
    if (![profile isKindOfClass:NSDictionary.class]) return nil;
    return [NSString stringWithFormat:@"%s/instances/%@/%@",
        getenv("AME_HOME"), getPrefObject(@"general.game_directory"),
        [PLProfiles profile:profile resolveKey:@"gameDir"]].stringByStandardizingPath;
}

- (NSString *)folderForType:(NSString *)type world:(NSString *)world gameDir:(NSString *)gameDir {
    if ([type isEqualToString:@"datapack"]) {
        if (!CBIsSafeName(world)) return nil;
        return [NSString pathWithComponents:@[gameDir, @"saves", world, @"datapacks"]];
    }
    NSString *sub = @{
        @"mod": @"mods",
        @"resourcepack": @"resourcepacks",
        @"shader": @"shaderpacks",
        @"world": @"saves"
    }[type ?: @""];
    return sub ? [gameDir stringByAppendingPathComponent:sub] : nil;
}

- (NSString *)pathForEntry:(NSDictionary *)entry gameDir:(NSString *)gameDir {
    NSString *file = CBString(entry[@"file"]);
    if (!CBIsSafeName(file)) return nil;
    NSString *folder = [self folderForType:CBString(entry[@"type"]) world:CBString(entry[@"world"]) gameDir:gameDir];
    if (!folder) return nil;
    NSString *path = [folder stringByAppendingPathComponent:file], *off = [path stringByAppendingString:@".disabled"];
    NSFileManager *fm = NSFileManager.defaultManager;
    return ![fm fileExistsAtPath:path] && [fm fileExistsAtPath:off] ? off : path;
}

#pragma mark - "My mods": everything in the folder, also what was put there by hand

// Reading every jar takes a moment: what was read once is kept as long as the file stays the same
- (NSString *)sha1OfMod:(NSString *)path about:(NSDictionary *)about {
    static NSString *const Store = @"crystall.modHashes";
    static NSMutableDictionary *known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ known = [[NSUserDefaults.standardUserDefaults dictionaryForKey:Store] mutableCopy] ?: [NSMutableDictionary new]; });
    NSString *name = path.lastPathComponent;
    if ([name hasSuffix:@".disabled"]) name = name.stringByDeletingPathExtension;
    NSString *key = [NSString stringWithFormat:@"%@ %llu %.0f", name, about.fileSize, about.fileModificationDate.timeIntervalSince1970];
    @synchronized (known) {
        NSString *sha1 = CBString(known[key]);
        if (sha1.length == 40) return sha1;
    }
    NSString *sha1 = CBSHA1OfFile(path);
    if (sha1.length != 40) return @"";
    @synchronized (known) {
        if (known.count > 2000) [known removeAllObjects];
        known[key] = sha1;
        [NSUserDefaults.standardUserDefaults setObject:known.copy forKey:Store];
    }
    return sha1;
}

- (void)modList:(NSString *)profileKey reply:(CBReply)reply {
    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir) return reply(@[], nil);
    NSMutableDictionary *keys = [NSMutableDictionary new];
    NSDictionary *index = [self loadIndex:gameDir];
    for (NSString *key in index) {
        NSDictionary *entry = CBDict(index[key]);
        if ([CBString(entry[@"type"]) isEqualToString:@"mod"] && CBString(entry[@"file"])) keys[entry[@"file"]] = key;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *folder = [gameDir stringByAppendingPathComponent:@"mods"];
        NSMutableArray *list = [NSMutableArray new];
        for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            @autoreleasepool {
                BOOL off = [name hasSuffix:@".disabled"];
                NSString *plain = off ? name.stringByDeletingPathExtension : name;
                if ([name hasPrefix:@"."] || ![plain.pathExtension.lowercaseString isEqualToString:@"jar"]) continue;
                NSString *path = [folder stringByAppendingPathComponent:name];
                NSDictionary *about = [fm attributesOfItemAtPath:path error:nil];
                if (![about.fileType isEqualToString:NSFileTypeRegular]) continue;
                // On and off at once: the one that is on counts
                if (off && [fm fileExistsAtPath:[folder stringByAppendingPathComponent:plain]]) continue;
                [list addObject:@{@"file": plain, @"on": @(!off), @"size": @(about.fileSize), @"sha1": [self sha1OfMod:path about:about], @"key": keys[plain] ?: @""}];
            }
        }
        [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [(NSString *)a[@"file"] localizedStandardCompare:b[@"file"]]; }];
        reply(list, nil);
    });
}

// Off: the file gets another ending, no mod loader looks at it then
- (NSString *)switchMods:(NSArray *)files on:(BOOL)on profile:(NSString *)profileKey {
    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir || ![files isKindOfClass:NSArray.class]) return localize(@"browse.error.profile", nil);
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *file in files) {
        if (!CBIsSafeName(file)) return localize(@"browse.error.save", nil);
        NSString *path = [NSString pathWithComponents:@[gameDir, @"mods", file]], *off = [path stringByAppendingString:@".disabled"];
        NSString *from = on ? off : path, *to = on ? path : off;
        if (![fm fileExistsAtPath:from]) continue;
        NSError *error;
        [fm removeItemAtPath:to error:nil];
        if (![fm moveItemAtPath:from toPath:to error:&error]) return error.localizedDescription;
    }
    return nil;
}

- (NSString *)removeMod:(NSString *)file profile:(NSString *)profileKey {
    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir || !CBIsSafeName(file)) return localize(@"browse.error.profile", nil);
    NSString *path = [self pathForEntry:@{@"type": @"mod", @"file": file} gameDir:gameDir];
    NSError *error;
    if (![NSFileManager.defaultManager removeItemAtPath:path error:&error]) return error.localizedDescription;
    return nil;  // the index forgets it by itself, see installedForProfile:
}

#pragma mark - Index of installed content

- (NSMutableDictionary *)loadIndex:(NSString *)gameDir {
    NSData *data = [NSData dataWithContentsOfFile:[gameDir stringByAppendingPathComponent:CBIndexFileName]];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    return [json isKindOfClass:NSMutableDictionary.class] ? json : [NSMutableDictionary new];
}

- (void)saveIndex:(NSDictionary *)index gameDir:(NSString *)gameDir {
    NSData *data = [NSJSONSerialization dataWithJSONObject:index options:NSJSONWritingPrettyPrinted error:nil];
    if (!data) return;
    [NSFileManager.defaultManager createDirectoryAtPath:gameDir withIntermediateDirectories:YES attributes:nil error:nil];
    [data writeToFile:[gameDir stringByAppendingPathComponent:CBIndexFileName] atomically:YES];
}

- (NSDictionary *)installedForProfile:(NSString *)profileKey {
    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir) return @{@"index": @{}, @"files": @{}};
    NSFileManager *fm = NSFileManager.defaultManager;

    // Forget what was deleted or renamed outside the browser
    NSMutableDictionary *index = [self loadIndex:gameDir];
    NSMutableDictionary *alive = [NSMutableDictionary new];
    NSMutableArray *asleep = [NSMutableArray new];
    for (NSString *key in index) {
        NSDictionary *entry = CBDict(index[key]);
        NSString *path = entry ? [self pathForEntry:entry gameDir:gameDir] : nil;
        if (path && [fm fileExistsAtPath:path]) alive[key] = entry;
        if (alive[key] && [path hasSuffix:@".disabled"]) [asleep addObject:key];
    }
    if (alive.count != index.count) {
        [self saveIndex:alive gameDir:gameDir];
    }

    // File names already there, so dependencies added by hand are not downloaded twice
    NSMutableDictionary *files = [NSMutableDictionary new];
    for (NSString *sub in @[@"mods", @"resourcepacks", @"shaderpacks"]) {
        NSMutableArray *names = [NSMutableArray new];
        for (NSString *name in [fm contentsOfDirectoryAtPath:[gameDir stringByAppendingPathComponent:sub] error:nil]) {
            if (![name hasPrefix:@"."]) [names addObject:name];
        }
        files[sub] = names;
    }
    NSDictionary *result = @{@"index": alive, @"files": files, @"off": asleep};
    return [NSJSONSerialization isValidJSONObject:result] ? result : @{@"index": @{}, @"files": files};
}

- (NSArray *)worldsForProfile:(NSString *)profileKey {
    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir) return @[];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *saves = [gameDir stringByAppendingPathComponent:@"saves"];
    NSMutableArray *worlds = [NSMutableArray new];
    for (NSString *name in [fm contentsOfDirectoryAtPath:saves error:nil]) {
        NSString *levelPath = [NSString pathWithComponents:@[saves, name, @"level.dat"]];
        if (!CBIsSafeName(name) || ![fm fileExistsAtPath:levelPath]) continue;
        NSDate *played = [fm attributesOfItemAtPath:levelPath error:nil].fileModificationDate;
        [worlds addObject:@{
            @"folder": name,
            @"name": name,
            @"played": @(played.timeIntervalSince1970 * 1000.0)
        }];
    }
    [worlds sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [(NSNumber *)b[@"played"] compare:(NSNumber *)a[@"played"]];
    }];
    return worlds;
}

- (void)openFolder:(NSDictionary *)body {
    NSString *gameDir = [self gameDirForProfile:CBString(body[@"profile"])];
    if (!gameDir) return;
    NSString *type = CBString(body[@"type"]);
    if ([type isEqualToString:@"datapack"] || [type isEqualToString:@"modpack"]) type = @"world";
    NSString *folder = [self folderForType:type world:nil gameDir:gameDir] ?: gameDir;
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [FolderBrowserViewController presentForPath:folder];
}

#pragma mark - Network

- (void)request:(NSDictionary *)body reply:(CBReply)reply {
    NSURL *url = [NSURL URLWithString:CBString(body[@"url"]) ?: @""];
    NSString *source = CBString(body[@"source"]);
    NSString *host = url.host.lowercaseString;
    BOOL https = [url.scheme.lowercaseString isEqualToString:@"https"];
    BOOL modrinth = [source isEqualToString:@"modrinth"] && [host isEqualToString:@"api.modrinth.com"];
    BOOL curseforge = [source isEqualToString:@"curseforge"] && [host isEqualToString:@"api.curseforge.com"];
    if (!https || !(modrinth || curseforge)) {
        reply(nil, @"blocked address");
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    NSString *method = CBString(body[@"method"]).uppercaseString;
    request.HTTPMethod = [method isEqualToString:@"POST"] ? @"POST" : @"GET";
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSString *payload = CBString(body[@"body"]);
    if ([request.HTTPMethod isEqualToString:@"POST"] && payload.length > 0) {
        request.HTTPBody = [payload dataUsingEncoding:NSUTF8StringEncoding];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    if (curseforge) {
        NSString *key = CBString(body[@"testKey"]);
        if (key.length == 0) key = [NSUserDefaults.standardUserDefaults stringForKey:CBCurseForgeKeyDefault];
        if (key.length == 0) {
            reply(@{@"status": @401, @"body": @""}, nil);
            return;
        }
        [request setValue:key forHTTPHeaderField:@"x-api-key"];
    }

    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            reply(nil, error.localizedDescription);
            return;
        }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        reply(@{@"status": @(status), @"body": text ?: @""}, nil);
    }] resume];
}

- (void)sendProgress:(NSString *)job received:(int64_t)received expected:(int64_t)expected {
    NSData *json = [NSJSONSerialization dataWithJSONObject:@[job, @(received), @(expected)] options:0 error:nil];
    if (!json) return;
    NSString *script = [NSString stringWithFormat:@"window.CrystallBrowse && window.CrystallBrowse.progress.apply(null, %@);",
        [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    [self.webView evaluateJavaScript:script completionHandler:nil];
}

// Downloads url to a temporary file, reporting progress to the page; done runs off the main thread.
- (void)download:(NSURL *)url job:(NSString *)job size:(int64_t)size done:(void (^)(NSString *path, NSString *error))done {
    __block NSTimer *timer = nil;
    NSURLSessionDownloadTask *task = [self.session downloadTaskWithURL:url
        completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [timer invalidate];
            timer = nil;
        });
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error || !location || status < 200 || status >= 300) {
            NSString *reason = error.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status];
            done(nil, [NSString stringWithFormat:localize(@"browse.error.download", nil), reason]);
            return;
        }
        // The file at location is deleted when this block returns
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [@"crystall-download-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        NSError *moveError;
        if (![NSFileManager.defaultManager moveItemAtURL:location toURL:[NSURL fileURLWithPath:path] error:&moveError]) {
            done(nil, [NSString stringWithFormat:localize(@"browse.error.download", nil), moveError.localizedDescription]);
            return;
        }
        done(path, nil);
    }];
    [task resume];

    __weak ContentBrowserViewController *weakSelf = self;
    timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
        ContentBrowserViewController *strongSelf = weakSelf;
        if (!strongSelf || task.state == NSURLSessionTaskStateCompleted || task.state == NSURLSessionTaskStateCanceling) {
            [t invalidate];
            return;
        }
        int64_t expected = task.countOfBytesExpectedToReceive > 0 ? task.countOfBytesExpectedToReceive : size;
        [strongSelf sendProgress:job received:task.countOfBytesReceived expected:expected];
    }];
    // Keep reporting while the list is being scrolled
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

#pragma mark - Installing

- (void)install:(NSDictionary *)body reply:(CBReply)reply {
    NSString *profileKey = CBString(body[@"profile"]);
    NSString *type = CBString(body[@"type"]);
    NSString *world = CBString(body[@"world"]);
    NSString *job = CBString(body[@"job"]) ?: @"";
    NSDictionary *file = CBDict(body[@"file"]);
    NSDictionary *meta = CBDict(body[@"meta"]);
    NSString *key = CBString(meta[@"key"]);
    NSString *filename = CBString(file[@"filename"]);
    NSString *sha1 = CBString(file[@"sha1"]).lowercaseString;
    NSURL *url = [NSURL URLWithString:CBString(file[@"url"]) ?: @""];
    BOOL isWorld = [type isEqualToString:@"world"];
    BOOL isDatapack = [type isEqualToString:@"datapack"];

    NSString *gameDir = [self gameDirForProfile:profileKey];
    if (!gameDir) {
        reply(nil, localize(@"browse.error.profile", nil));
        return;
    }
    NSString *folder = [self folderForType:type world:world gameDir:gameDir];
    if (!folder || key.length == 0 || !CBIsSafeName(filename) || !CBIsAllowedDownload(url)) {
        reply(nil, localize(@"browse.error.address", nil));
        return;
    }
    if (isDatapack && ![NSFileManager.defaultManager fileExistsAtPath:
            [NSString pathWithComponents:@[gameDir, @"saves", world, @"level.dat"]]]) {
        reply(nil, localize(@"browse.error.world", nil));
        return;
    }
    if (isWorld && ![filename.pathExtension.lowercaseString isEqualToString:@"zip"]) {
        reply(nil, localize(@"browse.error.world_zip", nil));
        return;
    }
    // An update of a mod that is off stays off. "replaces": the file of the older version, also one put there by hand
    NSString *replaces = [type isEqualToString:@"mod"] && CBIsSafeName(CBString(body[@"replaces"])) ? body[@"replaces"] : nil;
    NSString *indexKey = isDatapack ? [NSString stringWithFormat:@"%@@%@", key, world] : key;
    int64_t size = [file[@"size"] isKindOfClass:NSNumber.class] ? [file[@"size"] longLongValue] : 0;

    [self download:url job:job size:size done:^(NSString *path, NSString *error) {
        if (!path) {
            reply(nil, error);
            return;
        }
        NSFileManager *fm = NSFileManager.defaultManager;
        if (sha1.length > 0 && ![CBSHA1OfFile(path) isEqualToString:sha1]) {
            [fm removeItemAtPath:path error:nil];
            reply(nil, localize(@"browse.error.checksum", nil));
            return;
        }
        NSString *placeError = nil;
        NSString *placed = isWorld
            ? [ContentBrowserViewController extractWorld:path name:filename.stringByDeletingPathExtension into:folder error:&placeError]
            : [self moveFile:path named:filename into:folder error:&placeError];
        [fm removeItemAtPath:path error:nil];
        if (!placed) {
            reply(nil, placeError ?: localize(@"browse.error.save", nil));
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableDictionary *index = [self loadIndex:gameDir];
            NSDictionary *old = CBDict(index[indexKey]);
            NSString *placedPath = [folder stringByAppendingPathComponent:placed], *placedOff = [placedPath stringByAppendingString:@".disabled"];
            BOOL off = NO;
            if (replaces) {
                NSString *was = [folder stringByAppendingPathComponent:replaces], *wasOff = [was stringByAppendingString:@".disabled"];
                off = [fm fileExistsAtPath:wasOff] && ([was isEqualToString:placedPath] || ![fm fileExistsAtPath:was]);
                if (![was isEqualToString:placedPath]) [fm removeItemAtPath:was error:nil];
                [fm removeItemAtPath:wasOff error:nil];
            }
            // An update replaces the old file; a world is never deleted to make room
            if (old && !isWorld && ![CBString(old[@"file"]) isEqualToString:placed]) {
                NSString *oldPath = [self pathForEntry:old gameDir:gameDir];
                if (oldPath) [fm removeItemAtPath:oldPath error:nil];
            }
            if (!isWorld) [fm removeItemAtPath:placedOff error:nil];
            if (off) [fm moveItemAtPath:placedPath toPath:placedOff error:nil];
            NSMutableDictionary *entry = @{
                @"source": CBScalar(meta[@"source"]),
                @"id": CBScalar(meta[@"id"]),
                @"title": CBScalar(meta[@"title"]),
                @"type": type,
                @"file": placed,
                @"version": CBScalar(meta[@"version"]),
                @"versionName": CBScalar(meta[@"versionName"]),
                @"icon": CBScalar(meta[@"icon"]),
                @"date": @(NSDate.date.timeIntervalSince1970 * 1000.0)
            }.mutableCopy;
            if (isDatapack) entry[@"world"] = world;
            index[indexKey] = entry;
            [self saveIndex:index gameDir:gameDir];
            reply(@{@"ok": @YES, @"file": placed}, nil);
        });
    }];
}

- (NSString *)moveFile:(NSString *)path named:(NSString *)filename into:(NSString *)folder error:(NSString **)errorOut {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error;
    if (![fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&error]) {
        *errorOut = error.localizedDescription;
        return nil;
    }
    NSString *dest = [folder stringByAppendingPathComponent:filename];
    [fm removeItemAtPath:dest error:nil];
    if (![fm moveItemAtPath:path toPath:dest error:&error]) {
        *errorOut = error.localizedDescription;
        return nil;
    }
    return filename;
}

// Unpacks a world zip into saves/, wherever level.dat sits inside it. Returns the new folder name.
+ (NSString *)extractWorld:(NSString *)zipPath name:(NSString *)fallbackName into:(NSString *)saves error:(NSString **)errorOut {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error;
    UZKArchive *archive = [[UZKArchive alloc] initWithPath:zipPath error:&error];
    NSArray<UZKFileInfo *> *infos = archive ? [archive listFileInfo:&error] : nil;
    if (!infos) {
        *errorOut = localize(@"browse.error.world_zip", nil);
        return nil;
    }

    NSString *root = nil;
    NSUInteger depth = NSUIntegerMax;
    for (UZKFileInfo *info in infos) {
        NSString *name = [info.filename stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        if (info.isDirectory || [name hasPrefix:@"__MACOSX/"]) continue;
        NSArray *parts = [name componentsSeparatedByString:@"/"];
        if (![parts.lastObject isEqualToString:@"level.dat"]) continue;
        if (parts.count < depth) {
            depth = parts.count;
            root = [[parts subarrayWithRange:NSMakeRange(0, parts.count - 1)] componentsJoinedByString:@"/"];
        }
    }
    if (!root) {
        *errorOut = localize(@"browse.error.world_zip", nil);
        return nil;
    }

    NSString *folderName = CBFolderName(root.length > 0 ? root.lastPathComponent : fallbackName);
    NSString *dest = [saves stringByAppendingPathComponent:folderName];
    for (int n = 2; [fm fileExistsAtPath:dest]; n++) {
        dest = [saves stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ (%d)", folderName, n]];
    }
    if (![fm createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:&error]) {
        *errorOut = error.localizedDescription;
        return nil;
    }

    NSString *prefix = root.length > 0 ? [root stringByAppendingString:@"/"] : @"";
    for (UZKFileInfo *info in infos) {
        NSString *name = [info.filename stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        if (info.isDirectory || ![name hasPrefix:prefix]) continue;
        NSString *relative = [name substringFromIndex:prefix.length];
        NSArray *parts = [relative componentsSeparatedByString:@"/"];
        // Nothing may land outside the new world folder
        if (relative.length == 0 || [relative hasPrefix:@"/"] || [relative hasSuffix:@"/"] || [parts containsObject:@".."] || [parts containsObject:@"__MACOSX"]) continue;
        NSString *outPath = [dest stringByAppendingPathComponent:relative];
        [fm createDirectoryAtPath:outPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        // A full storage must not leave a world with parts missing (and the plain writeData: would end Crystall)
        __block NSError *full = nil;
        NSFileHandle *handle = [fm createFileAtPath:outPath contents:nil attributes:nil] ? [NSFileHandle fileHandleForWritingAtPath:outPath] : nil;
        if (!handle) {
            [fm removeItemAtPath:dest error:nil];
            *errorOut = localize(@"browse.error.save", nil);
            return nil;
        }
        BOOL ok = [archive extractBufferedDataFromFile:info.filename error:&error action:^(NSData *chunk, CGFloat percent) {
            NSError *writeError = nil;
            if (!full && ![handle writeData:chunk error:&writeError]) full = writeError ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
        }];
        [handle closeFile];
        if (!ok || full) {
            [fm removeItemAtPath:dest error:nil];
            *errorOut = full.localizedDescription ?: error.localizedDescription ?: localize(@"browse.error.world_zip", nil);
            return nil;
        }
    }
    return dest.lastPathComponent;
}

- (void)remove:(NSDictionary *)body reply:(CBReply)reply {
    NSString *gameDir = [self gameDirForProfile:CBString(body[@"profile"])];
    NSString *key = CBString(body[@"key"]);
    if (!gameDir || !key) {
        reply(nil, localize(@"browse.error.profile", nil));
        return;
    }
    NSMutableDictionary *index = [self loadIndex:gameDir];
    NSDictionary *entry = CBDict(index[key]);
    NSString *path = entry ? [self pathForEntry:entry gameDir:gameDir] : nil;
    if (path) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }
    [index removeObjectForKey:key];
    [self saveIndex:index gameDir:gameDir];
    reply(@{@"ok": @YES}, nil);
}

// Modrinth modpacks go through the existing modpack installer, which makes a new profile
- (void)installModpack:(NSDictionary *)body reply:(CBReply)reply {
    NSDictionary *file = CBDict(body[@"file"]);
    NSString *urlString = CBString(file[@"url"]);
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    NSString *sha1 = CBString(file[@"sha1"]);
    NSNumber *size = [file[@"size"] isKindOfClass:NSNumber.class] ? file[@"size"] : @0;
    if (!CBHostIsUnder(url, @[@"modrinth.com"]) || sha1.length == 0) {
        reply(nil, localize(@"browse.error.address", nil));
        return;
    }
    // The installer turns the title into a folder name
    NSString *title = [CBString(body[@"title"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    title = CBFolderName(title.length > 0 ? title : @"Modpack");
    NSString *versionName = CBString(body[@"name"]) ?: @"";
    NSDictionary *detail = @{
        @"title": title,
        @"versionNames": @[versionName],
        @"versionUrls": @[urlString],
        @"versionHashes": @[sha1],
        @"versionSizes": @[size]
    };

    // The installer takes the profile picture from a temporary icon.png
    NSString *iconPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"icon.png"];
    [NSFileManager.defaultManager removeItemAtPath:iconPath error:nil];
    void (^start)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [[ModrinthAPI new] installModpackFromDetail:detail atIndex:0];
            reply(@{@"ok": @YES}, nil);
        });
    };
    NSURL *iconURL = [NSURL URLWithString:CBString(body[@"icon"]) ?: @""];
    if (!CBHostIsUnder(iconURL, @[@"modrinth.com"])) {
        start();
        return;
    }
    [[self.session dataTaskWithURL:iconURL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (image) {
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
            format.scale = 1;
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(128, 128) format:format];
            NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
                [image drawInRect:CGRectMake(0, 0, 128, 128)];
            }];
            [png writeToFile:iconPath atomically:YES];
        }
        start();
    }] resume];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.pageLoaded = YES;
    [self sendFocusStyle];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    self.pageLoaded = NO;
    [webView reload];
}

- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    if (url.isFileURL && navigationAction.navigationType != WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }
    decisionHandler(WKNavigationActionPolicyCancel);
    NSString *scheme = url.scheme.lowercaseString;
    if (navigationAction.navigationType == WKNavigationTypeLinkActivated &&
        ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])) {
        openLink(self, url);
    }
}

@end
