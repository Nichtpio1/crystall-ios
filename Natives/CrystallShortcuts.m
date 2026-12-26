#import <WebKit/WebKit.h>
#import "CrystallShortcuts.h"
#import "intents/CrystallIntentsBridge.h"
#import "CrystallLoadingView.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "UIKit+hook.h"
#import "utils.h"

// The world a shortcut asked for: the launcher passes it to the game as --quickPlaySingleplayer
static const char *CSQuickPlayEnv = "CRYSTALL_QUICKPLAY";
// ...or the server, as --quickPlayMultiplayer (or --server/--port before Minecraft 1.20)
static const char *CSServerEnv = "CRYSTALL_QUICKPLAY_SERVER";

CFTypeRef SecTaskCopyValueForEntitlement(void *task, NSString *entitlement, CFErrorRef *error);
void *SecTaskCreateFromSelf(CFAllocatorRef allocator);

@interface CrystallIconRenderer : NSObject <WKNavigationDelegate>
@property(nonatomic) WKWebView *web;
@property(nonatomic, copy) NSString *scene;
@property(nonatomic, copy) void (^done)(UIImage *);
@end

@implementation CrystallIconRenderer

// Draws one still frame of a live wallpaper, square, for the icon
- (void)renderScene:(NSString *)scene in:(UIView *)host done:(void (^)(UIImage *))done {
    self.scene = scene;
    self.done = done;
    NSURL *file = [NSBundle.mainBundle URLForResource:@"wallpaper" withExtension:@"html"];
    if (!file) { done(nil); return; }
    NSURLComponents *url = [NSURLComponents componentsWithURL:file resolvingAgainstBaseURL:NO];
    url.query = [NSString stringWithFormat:@"w=%@&icon=1", scene];
    self.web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 360, 360) configuration:[WKWebViewConfiguration new]];
    self.web.navigationDelegate = self;
    self.web.userInteractionEnabled = NO;
    self.web.alpha = 0.01;
    [host addSubview:self.web];
    [self.web loadFileURL:url.URL allowingReadAccessToURL:file.URLByDeletingLastPathComponent];
    // Never wait forever: without a picture the icon still gets made
    __weak CrystallIconRenderer *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf finish:nil]; });
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    __weak CrystallIconRenderer *weakSelf = self;
    // A moment for the scene to build, then one frame read back as a picture
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [webView evaluateJavaScript:@"window.wallpaper && wallpaper.snapshot ? wallpaper.snapshot() : ''" completionHandler:^(id result, NSError *error) {
            UIImage *image = nil;
            if ([result isKindOfClass:NSString.class] && [result hasPrefix:@"data:image/png;base64,"]) {
                NSData *data = [[NSData alloc] initWithBase64EncodedString:[result substringFromIndex:22] options:0];
                image = [UIImage imageWithData:data];
            }
            [weakSelf finish:image];
        }];
    });
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self finish:nil]; }
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self finish:nil]; }

- (void)finish:(UIImage *)image {
    if (!self.done) return;
    void (^done)(UIImage *) = self.done;
    self.done = nil;
    [self.web removeFromSuperview];
    self.web.navigationDelegate = nil;
    self.web = nil;
    done(image);
}

@end

#pragma mark -

static CrystallIconRenderer *activeRenderer;
static NSMutableDictionary *pendingPlay;
static NSTimer *pendingTimer;
static NSString *lastHandled;
static CFTimeInterval lastHandledAt;

@interface CrystallShortcuts ()
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile;
+ (NSArray<NSDictionary *> *)serversForProfile:(NSDictionary *)profile;
+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world;
+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world server:(NSString *)server;
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile inDirectory:(NSString *)directory;
+ (NSArray<NSDictionary *> *)serversForProfile:(NSDictionary *)profile inDirectory:(NSString *)directory;
// Every game directory: {name, current, instances: [{key, name, version, icon, worlds, servers}]}
+ (NSArray *)directoriesWithIcons:(NSURL *)folder;
@end

#pragma mark servers.dat

// servers.dat is plain (uncompressed) NBT: a compound holding a "servers" list of {name, ip, ...}.
// Strings, lists and compounds are read; numbers and arrays are only stepped over.
static BOOL CSNBTHas(size_t n, size_t p, size_t count) { return p <= n && count <= n - p; }

static int32_t CSNBTInt(const uint8_t *b, size_t p) {
    return (int32_t)((uint32_t)b[p] << 24 | (uint32_t)b[p + 1] << 16 | (uint32_t)b[p + 2] << 8 | (uint32_t)b[p + 3]);
}

static id CSNBTRead(const uint8_t *b, size_t n, size_t *p, uint8_t type, int depth) {
    static const size_t fixed[] = {0, 1, 2, 4, 8, 4, 8};
    if (depth > 32) return nil;
    if (type >= 1 && type <= 6) {
        if (!CSNBTHas(n, *p, fixed[type])) return nil;
        *p += fixed[type];
        return NSNull.null;
    }
    switch (type) {
        case 7: case 11: case 12: {
            if (!CSNBTHas(n, *p, 4)) return nil;
            int32_t count = CSNBTInt(b, *p);
            *p += 4;
            size_t unit = type == 7 ? 1 : (type == 11 ? 4 : 8);
            if (count < 0 || !CSNBTHas(n, *p, (size_t)count * unit)) return nil;
            *p += (size_t)count * unit;
            return NSNull.null;
        }
        case 8: {
            if (!CSNBTHas(n, *p, 2)) return nil;
            size_t length = (size_t)b[*p] << 8 | (size_t)b[*p + 1];
            *p += 2;
            if (!CSNBTHas(n, *p, length)) return nil;
            NSString *text = [[NSString alloc] initWithBytes:b + *p length:length encoding:NSUTF8StringEncoding];
            *p += length;
            return text ?: @"";
        }
        case 9: {
            if (!CSNBTHas(n, *p, 5)) return nil;
            uint8_t inner = b[*p];
            int32_t count = CSNBTInt(b, *p + 1);
            *p += 5;
            if (count < 0) return nil;
            NSMutableArray *list = [NSMutableArray new];
            for (int32_t i = 0; i < count; i++) {
                id item = CSNBTRead(b, n, p, inner, depth + 1);
                if (!item) return nil;
                [list addObject:item];
            }
            return list;
        }
        case 10: {
            NSMutableDictionary *compound = [NSMutableDictionary new];
            while (CSNBTHas(n, *p, 1)) {
                uint8_t inner = b[*p];
                *p += 1;
                if (inner == 0) return compound;
                NSString *name = CSNBTRead(b, n, p, 8, depth + 1);
                if (![name isKindOfClass:NSString.class]) return nil;
                id value = CSNBTRead(b, n, p, inner, depth + 1);
                if (!value) return nil;
                compound[name] = value;
            }
            return nil;
        }
    }
    return nil;
}

@implementation CrystallShortcuts

#pragma mark Making a shortcut

+ (NSString *)gameDirForProfile:(NSDictionary *)profile {
    return [self gameDirForProfile:profile inDirectory:nil];
}

// The instance's own folder in a game directory (nil: the one in use)
+ (NSString *)gameDirForProfile:(NSDictionary *)profile inDirectory:(NSString *)directory {
    return [NSString stringWithFormat:@"%s/instances/%@/%@", getenv("AME_HOME"),
        directory ?: getPrefObject(@"general.game_directory"), [PLProfiles profile:(NSMutableDictionary *)profile resolveKey:@"gameDir"]].stringByStandardizingPath;
}

// Worlds of an instance, most recently played first: {folder, name, icon path}
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile {
    return [self worldsForProfile:profile inDirectory:nil];
}

+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile inDirectory:(NSString *)directory {
    NSString *saves = [[self gameDirForProfile:profile inDirectory:directory] stringByAppendingPathComponent:@"saves"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *worlds = [NSMutableArray new];
    for (NSString *folder in [fm contentsOfDirectoryAtPath:saves error:nil]) {
        NSString *path = [saves stringByAppendingPathComponent:folder];
        NSString *level = [path stringByAppendingPathComponent:@"level.dat"];
        NSDictionary *attributes = [fm attributesOfItemAtPath:level error:nil];
        if (!attributes) continue;
        [worlds addObject:@{@"folder": folder, @"date": attributes.fileModificationDate ?: NSDate.distantPast,
                            @"icon": [path stringByAppendingPathComponent:@"icon.png"]}];
    }
    [worlds sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    return worlds;
}

// The instance's multiplayer list, in its order: {name, address}
+ (NSArray<NSDictionary *> *)serversForProfile:(NSDictionary *)profile {
    return [self serversForProfile:profile inDirectory:nil];
}

+ (NSArray<NSDictionary *> *)serversForProfile:(NSDictionary *)profile inDirectory:(NSString *)directory {
    NSString *path = [[self gameDirForProfile:profile inDirectory:directory] stringByAppendingPathComponent:@"servers.dat"];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data.length < 3) return @[];
    const uint8_t *bytes = data.bytes;
    size_t length = data.length, position = 1;
    // A compound at the top; anything else (a gzip file, say) is not what Minecraft writes here
    if (bytes[0] != 10) return @[];
    if (![CSNBTRead(bytes, length, &position, 8, 0) isKindOfClass:NSString.class]) return @[];
    NSDictionary *root = CSNBTRead(bytes, length, &position, 10, 0);
    NSArray *list = [root isKindOfClass:NSDictionary.class] ? root[@"servers"] : nil;
    NSMutableArray *servers = [NSMutableArray new];
    for (NSDictionary *entry in [list isKindOfClass:NSArray.class] ? list : @[]) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSString *address = entry[@"ip"], *name = entry[@"name"];
        if (![address isKindOfClass:NSString.class] || address.length == 0) continue;
        BOOL named = [name isKindOfClass:NSString.class] && name.length > 0;
        [servers addObject:@{@"address": address, @"name": named ? name : address}];
    }
    return servers;
}

+ (void)present:(UIAlertController *)sheet from:(UIViewController *)vc sourceView:(UIView *)view {
    sheet.popoverPresentationController.sourceView = view ?: vc.view;
    sheet.popoverPresentationController.sourceRect = view ? view.bounds : CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
    [vc presentViewController:sheet animated:YES completion:nil];
}

+ (void)addToHomeScreen:(NSString *)profileName from:(UIViewController *)vc sourceView:(UIView *)sourceView {
    NSDictionary *profile = PLProfiles.current.profiles[profileName];
    if (!profile) return;
    NSArray *worlds = [self worldsForProfile:profile];
    if (worlds.count == 0) {
        [self chooseLookFor:profileName world:nil from:vc sourceView:sourceView];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:localize(@"crystall.shortcut.open", nil)
        message:localize(@"crystall.shortcut.open.message", nil) preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:localize(@"crystall.shortcut.instance", nil), profile[@"name"] ?: profileName]
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self chooseLookFor:profileName world:nil from:vc sourceView:sourceView];
    }]];
    for (NSDictionary *world in [worlds subarrayWithRange:NSMakeRange(0, MIN(worlds.count, (NSUInteger)12))]) {
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"🌍 %@", world[@"folder"]] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self chooseLookFor:profileName world:world from:vc sourceView:sourceView];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:sheet from:vc sourceView:sourceView];
}

+ (void)chooseLookFor:(NSString *)profileName world:(NSDictionary *)world from:(UIViewController *)vc sourceView:(UIView *)sourceView {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:localize(@"crystall.shortcut.look", nil)
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *scene in @[@"overworld", @"winter", @"aurora", @"nebula", @"silk"]) {
        NSString *title = localize([@"preference.title.wallpaper-" stringByAppendingString:scene], nil);
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self makeShortcutFor:profileName world:world scene:scene from:vc sourceView:sourceView];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:sheet from:vc sourceView:sourceView];
}

// The instance's own picture (a link or data: URL), or its world's icon.png
+ (UIImage *)badgeFor:(NSDictionary *)profile world:(NSDictionary *)world {
    UIImage *image = world ? [UIImage imageWithContentsOfFile:world[@"icon"]] : nil;
    if (!image && [profile[@"icon"] isKindOfClass:NSString.class]) {
        NSURL *url = [NSURL URLWithString:profile[@"icon"]];
        if ([url.scheme isEqualToString:@"data"] || url.isFileURL) {
            image = [UIImage imageWithData:[NSData dataWithContentsOfURL:url]];
        }
    }
    return image ?: CrystallCrystalIcon(180);
}

+ (UIImage *)iconWithBackground:(UIImage *)background badge:(UIImage *)badge {
    CGFloat size = 360;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        [UIColor.blackColor setFill];
        CGContextFillRect(c, CGRectMake(0, 0, size, size));
        if (background) [background drawInRect:CGRectMake(0, 0, size, size)];
        if (!badge) return;
        CGFloat b = size * 0.5;
        CGRect box = CGRectMake((size - b) / 2, (size - b) / 2, b, b);
        UIBezierPath *round = [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:b * 0.2];
        CGContextSaveGState(c);
        CGContextSetShadowWithColor(c, CGSizeMake(0, 6), 18, [UIColor colorWithWhite:0 alpha:0.55].CGColor);
        [[UIColor colorWithWhite:0 alpha:0.35] setFill];
        [round fill];
        CGContextRestoreGState(c);
        CGContextSaveGState(c);
        [round addClip];
        // Block art stays sharp
        CGContextSetInterpolationQuality(c, badge.size.width <= 128 ? kCGInterpolationNone : kCGInterpolationHigh);
        [badge drawInRect:box];
        CGContextRestoreGState(c);
        [[UIColor colorWithWhite:1 alpha:0.22] setStroke];
        round.lineWidth = 3;
        [round stroke];
    }];
}

+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world {
    return [self playLinkFor:profileName world:world server:nil];
}

+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world server:(NSString *)server {
    NSURLComponents *link = [NSURLComponents componentsWithString:@"crystall://play"];
    NSMutableArray *items = [NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"profile" value:profileName]];
    if (world) [items addObject:[NSURLQueryItem queryItemWithName:@"world" value:world]];
    if (server) [items addObject:[NSURLQueryItem queryItemWithName:@"server" value:server]];
    link.queryItems = items;
    return link.URL.absoluteString;
}

+ (BOOL)inLiveContainer {
    return NSClassFromString(@"LCSharedUtils") != nil || [NSUserDefaults respondsToSelector:NSSelectorFromString(@"lcLaunchURL")];
}

// What the Home Screen icon opens: our own link, or (inside LiveContainer, which iOS knows instead
// of us) LiveContainer's link that starts Crystall and hands it ours
+ (NSString *)iconLinkFor:(NSString *)playLink {
    if (![self inLiveContainer]) return playLink;
    NSString *bundleName = NSBundle.mainBundle.bundlePath.lastPathComponent;
    NSString *wrapped = [[playLink dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    NSURLComponents *link = [NSURLComponents componentsWithString:@"livecontainer://livecontainer-launch"];
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"bundle-name" value:bundleName],
                        [NSURLQueryItem queryItemWithName:@"open-url" value:wrapped]];
    // + and / in base64 must survive the trip
    link.percentEncodedQuery = [link.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    return link.URL.absoluteString;
}

+ (NSData *)profileWithLabel:(NSString *)label link:(NSString *)link icon:(UIImage *)icon {
    NSString *clipID = NSUUID.UUID.UUIDString, *profileID = NSUUID.UUID.UUIDString;
    NSDictionary *clip = @{
        @"PayloadType": @"com.apple.webClip.managed",
        @"PayloadVersion": @1,
        @"PayloadIdentifier": [@"com.crystall.shortcut.clip." stringByAppendingString:clipID],
        @"PayloadUUID": clipID,
        @"PayloadDisplayName": label,
        @"Label": label,
        @"URL": link,
        @"Icon": UIImagePNGRepresentation(icon) ?: [NSData data],
        @"IsRemovable": @YES,
        @"FullScreen": @NO,
        @"Precomposed": @YES,
        @"IgnoreManifestScope": @YES,
        // iOS hands a Web Clip to the default browser; Chrome and others do not pass app links on,
        // Safari does (it asks once whether to open Crystall)
        @"TargetApplicationBundleIdentifier": @"com.apple.mobilesafari"
    };
    NSDictionary *profile = @{
        @"PayloadContent": @[clip],
        @"PayloadType": @"Configuration",
        @"PayloadVersion": @1,
        @"PayloadIdentifier": [@"com.crystall.shortcut." stringByAppendingString:profileID],
        @"PayloadUUID": profileID,
        @"PayloadDisplayName": [NSString stringWithFormat:@"Crystall: %@", label],
        @"PayloadDescription": localize(@"crystall.shortcut.profile.description", nil),
        @"PayloadOrganization": @"Crystall",
        @"PayloadRemovalDisallowed": @NO
    };
    return [NSPropertyListSerialization dataWithPropertyList:profile format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}

+ (NSString *)safeFileName:(NSString *)label {
    return [[label componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:?*\"<>|"]] componentsJoinedByString:@"_"];
}

+ (void)present:(UIViewController *)shown on:(UIViewController *)vc sourceView:(UIView *)sourceView {
    shown.popoverPresentationController.sourceView = sourceView.window ? sourceView : vc.view;
    shown.popoverPresentationController.sourceRect = sourceView.window ? sourceView.bounds : CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
    [vc presentViewController:shown animated:YES completion:nil];
}

+ (void)makeShortcutFor:(NSString *)profileName world:(NSDictionary *)world scene:(NSString *)scene
    from:(UIViewController *)vc sourceView:(UIView *)sourceView {
    NSDictionary *profile = PLProfiles.current.profiles[profileName];
    NSString *label = world ? world[@"folder"] : (profile[@"name"] ?: profileName);
    UIImage *badge = [self badgeFor:profile world:world];
    activeRenderer = [CrystallIconRenderer new];
    [activeRenderer renderScene:scene in:vc.view done:^(UIImage *background) {
        activeRenderer = nil;
        UIImage *icon = [self iconWithBackground:background badge:badge];
        NSString *link = [self iconLinkFor:[self playLinkFor:profileName world:world[@"folder"]]];
        [self offerShortcutWithIcon:icon label:label link:link from:vc sourceView:sourceView];
    }];
}

// The Shortcuts app way: an "Open URLs" shortcut opens app links directly, whatever the default
// browser (a Web Clip goes through the browser, and Chrome does not pass them on)
+ (void)offerShortcutWithIcon:(UIImage *)icon label:(NSString *)label link:(NSString *)link
    from:(UIViewController *)vc sourceView:(UIView *)sourceView {
    UIPasteboard.generalPasteboard.string = link;
    NSString *png = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"Crystall - %@.png", [self safeFileName:label]]];
    [UIImagePNGRepresentation(icon) writeToFile:png atomically:YES];
    __weak UIViewController *weakVC = vc;
    UIAlertController *steps = [UIAlertController alertControllerWithTitle:localize(@"crystall.shortcut.steps.title", nil)
        message:localize(@"crystall.shortcut.steps", nil) preferredStyle:UIAlertControllerStyleAlert];
    [steps addAction:[UIAlertAction actionWithTitle:localize(@"crystall.shortcut.save_icon", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIActivityViewController *save = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:png]] applicationActivities:nil];
        save.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
            // The link again (saving may have replaced the clipboard), then on to Shortcuts
            UIPasteboard.generalPasteboard.string = link;
            if (completed) [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"shortcuts://create-shortcut"] options:@{} completionHandler:nil];
        };
        if (weakVC) [self present:save on:weakVC sourceView:sourceView];
    }]];
    [steps addAction:[UIAlertAction actionWithTitle:localize(@"crystall.shortcut.open_shortcuts", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIPasteboard.generalPasteboard.string = link;
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"shortcuts://create-shortcut"] options:@{} completionHandler:nil];
    }]];
    // The older way, for Safari as the default browser
    [steps addAction:[UIAlertAction actionWithTitle:localize(@"crystall.shortcut.webclip", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSData *data = [self profileWithLabel:label link:link icon:icon];
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"Crystall - %@.mobileconfig", [self safeFileName:label]]];
        if (!weakVC || ![data writeToFile:path atomically:YES]) return;
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
            if (!completed || !weakVC) return;
            UIAlertController *done = [UIAlertController alertControllerWithTitle:localize(@"crystall.shortcut.webclip", nil)
                message:localize(@"crystall.shortcut.webclip.steps", nil) preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
            [weakVC presentViewController:done animated:YES completion:nil];
        };
        [self present:share on:weakVC sourceView:sourceView];
    }]];
    [steps addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:steps animated:YES completion:nil];
}

#pragma mark Opening a shortcut

+ (BOOL)handleURL:(NSURL *)url {
    NSString *scheme = url.scheme.lowercaseString;
    // A LiveContainer link that reached us while running: the link it carries is ours
    if ([scheme hasPrefix:@"livecontainer"]) {
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
            if (![item.name isEqualToString:@"open-url"] || item.value.length == 0) continue;
            NSData *data = [[NSData alloc] initWithBase64EncodedString:item.value options:NSDataBase64DecodingIgnoreUnknownCharacters];
            NSString *inner = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            return inner ? [self handleURL:[NSURL URLWithString:inner]] : NO;
        }
        return NO;
    }
    if (![scheme isEqualToString:@"crystall"] || ![url.host isEqualToString:@"play"]) return NO;
    // LiveContainer and iOS may both deliver the same link
    if ([url.absoluteString isEqualToString:lastHandled] && CACurrentMediaTime() - lastHandledAt < 10) return YES;
    lastHandled = url.absoluteString;
    lastHandledAt = CACurrentMediaTime();

    NSMutableDictionary *request = [NSMutableDictionary new];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        if (item.value.length) request[item.name] = item.value;
    }
    if (!request[@"profile"]) return YES;
    [self playSoon:request];
    return YES;
}

+ (void)play:(NSString *)profileName server:(NSString *)address {
    if (profileName.length && address.length) [self playSoon:@{@"profile": profileName, @"server": address}];
}

+ (void)playSoon:(NSDictionary *)request {
    pendingPlay = request.mutableCopy;
    [pendingTimer invalidate];
    __block int tries = 0;
    // At a cold start the launcher needs a moment to load its profiles and versions
    pendingTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        if ([self tryPendingPlay] || ++tries > 60) {
            [timer invalidate];
            pendingTimer = nil;
            pendingPlay = nil;
        }
    }];
}

+ (void)handleLaunchURLFromContainer {
    SEL getter = NSSelectorFromString(@"lcLaunchURL");
    if (![NSUserDefaults respondsToSelector:getter]) return;
    id (*call)(id, SEL) = (id (*)(id, SEL))[NSUserDefaults methodForSelector:getter];
    id value = call(NSUserDefaults.class, getter);
    NSURL *url = [value isKindOfClass:NSURL.class] ? value : ([value isKindOfClass:NSString.class] ? [NSURL URLWithString:value] : nil);
    if (url) [self handleURL:url];
}

+ (LauncherNavigationController *)findLauncherIn:(UIViewController *)vc {
    if (!vc) return nil;
    if ([vc isKindOfClass:LauncherNavigationController.class]) return (LauncherNavigationController *)vc;
    NSArray *children = vc.childViewControllers;
    if ([vc isKindOfClass:UISplitViewController.class]) children = ((UISplitViewController *)vc).viewControllers;
    for (UIViewController *child in children) {
        LauncherNavigationController *found = [self findLauncherIn:child];
        if (found) return found;
    }
    return nil;
}

+ (BOOL)tryPendingPlay {
    NSDictionary *request = pendingPlay;
    if (!request) return YES;
    UIWindow *window = UIWindow.mainWindow;
    LauncherNavigationController *nav = [self findLauncherIn:window.rootViewController];
    // Not ready yet, or a game is already running
    if (!nav || !nav.view.window || nav.presentedViewController) return NO;
    // A widget set up for another game directory: switch to it first (as Settings does), then try
    // again once its instances are loaded
    NSString *directory = request[@"dir"];
    if (directory.length && !getenv("DEMO_LOCK") && ![directory isEqualToString:getPrefObject(@"general.game_directory")]) {
        if (request[@"switched"]) return YES;
        pendingPlay[@"switched"] = @YES;
        NSString *folder = [NSString stringWithFormat:@"%s/instances/%@", getenv("AME_HOME"), directory];
        BOOL isFolder = NO;
        if (![directory containsString:@"/"] && [NSFileManager.defaultManager fileExistsAtPath:folder isDirectory:&isFolder] && isFolder) {
            [self switchGameDirectoryTo:directory folder:folder nav:nav];
        }
        return NO;
    }
    NSString *name = request[@"profile"];
    if (!PLProfiles.current.profiles[name]) return YES;
    if (![nav respondsToSelector:@selector(readyToPlay)] || ![nav readyToPlay]) return NO;
    [nav selectProfileNamed:name];
    if (request[@"world"]) {
        setenv(CSQuickPlayEnv, [request[@"world"] UTF8String], 1);
    } else {
        unsetenv(CSQuickPlayEnv);
    }
    if (request[@"server"] && !request[@"world"]) {
        setenv(CSServerEnv, [request[@"server"] UTF8String], 1);
        // Before 1.20 the game does not know the name of a server it was started into: the World Viewer looks here
        NSMutableArray *joined = [[NSUserDefaults.standardUserDefaults arrayForKey:@"crystall.joined"] ?: @[] mutableCopy];
        [joined addObject:@{@"address": request[@"server"], @"at": NSDate.date}];
        if (joined.count > 200) [joined removeObjectAtIndex:0];
        [NSUserDefaults.standardUserDefaults setObject:joined forKey:@"crystall.joined"];
    } else {
        unsetenv(CSServerEnv);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [nav playFromHome];
    });
    return YES;
}

+ (void)switchGameDirectoryTo:(NSString *)directory folder:(NSString *)folder nav:(LauncherNavigationController *)nav {
    setPrefObject(@"general.game_directory", directory);
    NSString *link = @(getenv("GAME_DIR"));
    [NSFileManager.defaultManager removeItemAtPath:link error:nil];
    [NSFileManager.defaultManager createSymbolicLinkAtPath:link withDestinationPath:folder error:nil];
    [NSFileManager.defaultManager changeCurrentDirectoryPath:link];
    toggleIsolatedPref(NO);
    if ([nav respondsToSelector:@selector(reloadProfileList)]) [nav reloadProfileList];
}

#pragma mark Widgets

// An instance icon for the widget: a small PNG in the shared folder, named after its contents
+ (NSString *)widgetIcon:(NSString *)icon folder:(NSURL *)folder {
    NSURL *icons = [folder URLByAppendingPathComponent:@"icons" isDirectory:YES];
    UIImage *image = nil;
    NSString *name = nil;
    if ([icon isKindOfClass:NSString.class] && [icon hasPrefix:@"data:image"]) {
        name = [NSString stringWithFormat:@"i%lx.png", (unsigned long)icon.hash];
        if ([[icons URLByAppendingPathComponent:name] checkResourceIsReachableAndReturnError:nil]) return name;
        NSRange comma = [icon rangeOfString:@","];
        NSData *data = comma.location != NSNotFound ? [[NSData alloc] initWithBase64EncodedString:[icon substringFromIndex:comma.location + 1] options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
        image = data ? [UIImage imageWithData:data] : nil;
    }
    if (!image) {
        // No picture of its own: Crystall's crystal, in the colour picked in Settings
        name = [NSString stringWithFormat:@"crystal-%@.png", [getPrefObject(@"general.loading_style") description] ?: @"0"];
        if ([[icons URLByAppendingPathComponent:name] checkResourceIsReachableAndReturnError:nil]) return name;
        image = CrystallCrystalIcon(120);
    }
    if (!image) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(120, 120) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0, 0, 120, 120)];
    }];
    NSData *png = UIImagePNGRepresentation(small);
    [NSFileManager.defaultManager createDirectoryAtURL:icons withIntermediateDirectories:YES attributes:nil error:nil];
    return [png writeToURL:[icons URLByAppendingPathComponent:name] atomically:YES] ? name : nil;
}

// Every game directory with its instances, their worlds and servers, for the widget's setup
+ (NSArray *)widgetDirectoriesWithIcons:(NSURL *)folder {
    return [self directoriesWithIcons:folder];
}

+ (NSArray *)directoriesWithIcons:(NSURL *)folder {
    NSString *root = [NSString stringWithFormat:@"%s/instances", getenv("AME_HOME")];
    NSString *current = getPrefObject(@"general.game_directory");
    NSMutableArray *names = [NSMutableArray new];
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        BOOL isFolder = NO;
        if ([name hasPrefix:@"."] || ![NSFileManager.defaultManager fileExistsAtPath:[root stringByAppendingPathComponent:name] isDirectory:&isFolder] || !isFolder) continue;
        [names addObject:name];
    }
    if (current.length && ![names containsObject:current]) [names insertObject:current atIndex:0];
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *dir in names) {
        BOOL isCurrent = [dir isEqualToString:current];
        NSDictionary *profiles = isCurrent ? PLProfiles.current.profiles :
            parseJSONFromFile([NSString stringWithFormat:@"%@/%@/launcher_profiles.json", root, dir])[@"profiles"];
        if (![profiles isKindOfClass:NSDictionary.class]) profiles = @{};
        NSMutableArray *instances = [NSMutableArray new];
        for (NSString *key in [profiles.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
            NSDictionary *profile = profiles[key];
            if (![key isKindOfClass:NSString.class] || ![profile isKindOfClass:NSDictionary.class]) continue;
            NSString *title = [profile[@"name"] isKindOfClass:NSString.class] && [profile[@"name"] length] ? profile[@"name"] : key;
            NSString *version = [profile[@"lastVersionId"] isKindOfClass:NSString.class] ? profile[@"lastVersionId"] : @"";
            NSMutableArray *worlds = [NSMutableArray new], *servers = [NSMutableArray new];
            NSArray *list = [self worldsForProfile:profile inDirectory:dir];
            for (NSDictionary *world in [list subarrayWithRange:NSMakeRange(0, MIN(list.count, (NSUInteger)20))]) [worlds addObject:world[@"folder"]];
            for (NSDictionary *server in [self serversForProfile:profile inDirectory:dir]) {
                [servers addObject:@{@"name": server[@"name"] ?: @"", @"address": server[@"address"] ?: @""}];
            }
            NSMutableDictionary *entry = [@{@"key": key, @"name": title, @"version": version, @"worlds": worlds, @"servers": servers} mutableCopy];
            NSString *icon = folder ? [self widgetIcon:profile[@"icon"] folder:folder] : nil;
            if (icon) entry[@"icon"] = icon;
            [instances addObject:entry];
        }
        [out addObject:@{@"name": dir, @"current": @(isCurrent), @"instances": instances}];
    }
    return out;
}

// The app groups Crystall may share with the widget extension. SideStore renames them on install
// (and says so in ALTAppGroups); otherwise they are the ones Crystall is signed with.
+ (NSArray<NSString *> *)appGroupCandidates:(NSString **)source {
    NSArray *groups = NSBundle.mainBundle.infoDictionary[@"ALTAppGroups"];
    if ([groups isKindOfClass:NSArray.class] && groups.count > 0) {
        if (source) *source = @"ALTAppGroups";
        return groups;
    }
    void *task = SecTaskCreateFromSelf(NULL);
    CFTypeRef value = task ? SecTaskCopyValueForEntitlement(task, @"com.apple.security.application-groups", NULL) : NULL;
    if (task) CFRelease(task);
    groups = value ? (__bridge_transfer id)value : nil;
    if (source) *source = @"entitlement";
    return [groups isKindOfClass:NSArray.class] ? groups : @[];
}

+ (NSString *)appGroup {
    for (id group in [self appGroupCandidates:nil]) {
        if ([group isKindOfClass:NSString.class] &&
            [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group]) return group;
    }
    return nil;
}

+ (void)exportForWidgets {
    NSString *group = [self appGroup];
    NSURL *folder = group ? [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group] : nil;
    NSMutableArray *instances = [NSMutableArray new], *worlds = [NSMutableArray new], *servers = [NSMutableArray new];
    for (NSString *name in CrystallIntentInstanceNames()) {
        NSDictionary *profile = PLProfiles.current.profiles[name];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        NSString *version = profile[@"lastVersionId"];
        [instances addObject:@{@"name": name, @"version": [version isKindOfClass:NSString.class] ? version : @""}];
        NSArray *list = [self worldsForProfile:profile];
        for (NSDictionary *world in [list subarrayWithRange:NSMakeRange(0, MIN(list.count, (NSUInteger)20))]) {
            [worlds addObject:@{@"instance": name, @"folder": world[@"folder"]}];
        }
        for (NSDictionary *server in [self serversForProfile:profile]) {
            [servers addObject:@{@"instance": name, @"name": server[@"name"], @"address": server[@"address"]}];
        }
    }
    NSString *written = @"no shared folder, nothing written";
    if (folder) {
        NSURL *file = [folder URLByAppendingPathComponent:@"widgets.json"];
        NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"instances": instances, @"worlds": worlds, @"servers": servers,
            @"dirs": [self widgetDirectoriesWithIcons:folder]} options:0 error:nil];
        // No instances (yet): the widgets keep what they had
        if (instances.count == 0 && [file checkResourceIsReachableAndReturnError:nil]) {
            written = @"kept (no instances loaded yet)";
        } else if (json && ![[NSData dataWithContentsOfURL:file] isEqualToData:json]) {
            BOOL ok = [json writeToURL:file atomically:YES];
            written = ok ? @"written" : @"could not be written";
            // WidgetCenter is Swift-only: intents/CrystallIntents.swift has the class (if it was built)
            Class reloader = NSClassFromString(@"CrystallWidgetReloader");
            if (ok && [reloader respondsToSelector:@selector(reload)]) [reloader performSelector:@selector(reload)];
        } else {
            written = @"unchanged";
        }
    }
    [self writeWidgetCheck:group folder:folder written:written counts:@[@(instances.count), @(worlds.count), @(servers.count)]];
}

// "Widget check.txt" in Crystall's folder in the Files app: what Crystall and its widget see, for
// finding out why the widget is missing
+ (void)writeWidgetCheck:(NSString *)group folder:(NSURL *)folder written:(NSString *)written counts:(NSArray *)counts {
    NSString *source = nil;
    NSArray *candidates = [self appGroupCandidates:&source];
    NSMutableString *text = [NSMutableString new];
    [text appendFormat:@"Crystall widget check, %@\n\n", [NSISO8601DateFormatter stringFromDate:NSDate.date timeZone:NSTimeZone.localTimeZone formatOptions:NSISO8601DateFormatWithInternetDateTime]];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    [text appendFormat:@"App: %@ %@ (%@), iOS %@\n", info[@"CFBundleIdentifier"], info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"], UIDevice.currentDevice.systemVersion];
    NSString *appex = [NSBundle.mainBundle.builtInPlugInsPath stringByAppendingPathComponent:@"CrystallWidgets.appex"];
    NSBundle *widget = [NSBundle bundleWithPath:appex];
    [text appendFormat:@"Widget in the app: %@\n", widget ? [NSString stringWithFormat:@"yes, %@", widget.bundleIdentifier] : @"no"];
    [text appendFormat:@"App groups (%@): %@\n", source, candidates.count ? [candidates componentsJoinedByString:@", "] : @"none"];
    for (id name in candidates) {
        if (![name isKindOfClass:NSString.class]) continue;
        BOOL reachable = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:name] != nil;
        [text appendFormat:@"  %@: %@\n", name, reachable ? @"shared folder reachable" : @"not reachable"];
    }
    [text appendFormat:@"Shared folder used: %@\n", group ?: @"none"];
    [text appendFormat:@"widgets.json: %@ (%@ instances, %@ worlds, %@ servers)\n\n", written, counts[0], counts[1], counts[2]];
    NSString *log = folder ? [NSString stringWithContentsOfURL:[folder URLByAppendingPathComponent:@"widget-log.txt"] encoding:NSUTF8StringEncoding error:nil] : nil;
    [text appendString:@"What the widget did (newest last):\n"];
    [text appendString:log.length ? log : @"nothing: iOS has not started the widget yet (or it could not reach the shared folder)\n"];
    // What the widget wrote when it crashed (and Swift's error messages), the end of it
    NSString *crash = folder ? [NSString stringWithContentsOfURL:[folder URLByAppendingPathComponent:@"widget-crash.txt"] encoding:NSUTF8StringEncoding error:nil] : nil;
    if (crash.length > 6000) crash = [crash substringFromIndex:crash.length - 6000];
    [text appendString:@"\nWidget crash log (end):\n"];
    [text appendString:crash.length ? crash : @"nothing\n"];
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (documents) {
        [text writeToFile:[documents stringByAppendingPathComponent:@"Widget check.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

@end

#pragma mark - For the Shortcuts app's actions (intents/CrystallIntents.swift)

NSArray<NSString *> *CrystallIntentInstanceNames(void) {
    NSArray *names = PLProfiles.current.profiles.allKeys ?: @[];
    return [names sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

NSArray<NSArray<NSString *> *> *CrystallIntentWorlds(void) {
    NSMutableArray *all = [NSMutableArray new];
    for (NSString *name in CrystallIntentInstanceNames()) {
        NSDictionary *profile = PLProfiles.current.profiles[name];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        for (NSDictionary *world in [CrystallShortcuts worldsForProfile:profile]) {
            NSString *folder = world[@"folder"];
            if (folder.length) [all addObject:@[name, folder]];
        }
    }
    return all;
}

NSArray<NSArray<NSString *> *> *CrystallIntentServers(void) {
    NSMutableArray *all = [NSMutableArray new];
    for (NSString *name in CrystallIntentInstanceNames()) {
        NSDictionary *profile = PLProfiles.current.profiles[name];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        for (NSDictionary *server in [CrystallShortcuts serversForProfile:profile]) {
            [all addObject:@[name, server[@"address"], server[@"name"]]];
        }
    }
    return all;
}

void CrystallIntentJoin(NSString *instance, NSString *address) {
    NSURL *url = [NSURL URLWithString:[CrystallShortcuts playLinkFor:instance world:nil server:address]];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (url) [CrystallShortcuts handleURL:url];
    });
}

NSArray<NSString *> *CrystallIntentDirectoryNames(void) {
    NSMutableArray *names = [NSMutableArray new];
    for (NSDictionary *dir in [CrystallShortcuts directoriesWithIcons:nil]) {
        if ([dir[@"current"] boolValue]) [names insertObject:dir[@"name"] atIndex:0];
        else [names addObject:dir[@"name"]];
    }
    return names;
}

NSArray<NSArray<NSString *> *> *CrystallIntentAllInstances(void) {
    NSMutableArray *all = [NSMutableArray new];
    for (NSDictionary *dir in [CrystallShortcuts directoriesWithIcons:nil]) {
        for (NSDictionary *instance in dir[@"instances"]) {
            [all addObject:@[dir[@"name"], instance[@"key"], instance[@"name"], instance[@"version"] ?: @""]];
        }
    }
    return all;
}

NSArray<NSArray<NSString *> *> *CrystallIntentAllWorlds(void) {
    NSMutableArray *all = [NSMutableArray new];
    for (NSDictionary *dir in [CrystallShortcuts directoriesWithIcons:nil]) {
        for (NSDictionary *instance in dir[@"instances"]) {
            for (NSString *folder in instance[@"worlds"]) [all addObject:@[dir[@"name"], instance[@"key"], folder]];
        }
    }
    return all;
}

NSArray<NSArray<NSString *> *> *CrystallIntentAllServers(void) {
    NSMutableArray *all = [NSMutableArray new];
    for (NSDictionary *dir in [CrystallShortcuts directoriesWithIcons:nil]) {
        for (NSDictionary *instance in dir[@"instances"]) {
            for (NSDictionary *server in instance[@"servers"]) {
                [all addObject:@[dir[@"name"], instance[@"key"], server[@"address"] ?: @"", server[@"name"] ?: @""]];
            }
        }
    }
    return all;
}

void CrystallIntentStart(NSString *directory, NSString *instance, NSString *world, NSString *server) {
    NSURLComponents *link = [NSURLComponents componentsWithString:[CrystallShortcuts playLinkFor:instance world:world.length ? world : nil
        server:(server.length && !world.length) ? server : nil]];
    NSMutableArray *items = link.queryItems.mutableCopy ?: [NSMutableArray new];
    if (directory.length) [items addObject:[NSURLQueryItem queryItemWithName:@"dir" value:directory]];
    link.queryItems = items;
    NSURL *url = link.URL;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (url) [CrystallShortcuts handleURL:url];
    });
}

void CrystallIntentPlay(NSString *instance, NSString *world) {
    NSURL *url = [NSURL URLWithString:[CrystallShortcuts playLinkFor:instance world:world.length ? world : nil]];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (url) [CrystallShortcuts handleURL:url];
    });
}
