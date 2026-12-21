#import <GameController/GameController.h>
#import <WebKit/WebKit.h>
#import "CrystallShortcuts.h"
#import "CrystallWorldViewer.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"

// Implemented in CrystallShortcuts.m
@interface CrystallShortcuts (WorldViewer)
+ (NSString *)gameDirForProfile:(NSDictionary *)profile;
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile;
@end

static NSString *const CWScheme = @"crystall-world";

#pragma mark - Files for the page

// Answers crystall-world://app/...: the page's own files, and under api/ the worlds and the game's jar
@interface CrystallWorldFiles : NSObject <WKURLSchemeHandler>
@property(nonatomic) NSArray<NSDictionary *> *worlds; // {name, path, version, group, date, icon}
@property(nonatomic) NSMutableSet<NSValue *> *running;
@property(nonatomic) dispatch_queue_t queue;
@end

@implementation CrystallWorldFiles

- (instancetype)init {
    self = [super init];
    self.running = [NSMutableSet new];
    self.queue = dispatch_queue_create("crystall.worldviewer", DISPATCH_QUEUE_CONCURRENT);
    NSMutableArray *worlds = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet new];
    NSDictionary *profiles = PLProfiles.current.profiles;
    for (NSString *key in profiles) {
        NSDictionary *profile = profiles[key];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        NSString *saves = [[CrystallShortcuts gameDirForProfile:profile] stringByAppendingPathComponent:@"saves"];
        for (NSDictionary *world in [CrystallShortcuts worldsForProfile:profile]) {
            NSString *path = [saves stringByAppendingPathComponent:world[@"folder"]];
            // Instances may share one folder
            if ([seen containsObject:path]) continue;
            [seen addObject:path];
            [worlds addObject:@{@"name": world[@"folder"], @"path": path, @"group": key, @"date": world[@"date"],
                @"version": [profile[@"lastVersionId"] isKindOfClass:NSString.class] ? profile[@"lastVersionId"] : @"",
                @"icon": @([NSFileManager.defaultManager fileExistsAtPath:world[@"icon"]])}];
        }
    }
    [worlds sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    self.worlds = worlds;
    return self;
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
    return best;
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
                          @"date": @([world[@"date"] timeIntervalSince1970] * 1000)}];
    }];
    return [self json:@{@"lang": currentLanguageCode(), @"worlds": list}];
}

// The dimensions that have something saved, and their region files
- (NSData *)infoOf:(NSDictionary *)world {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = world[@"path"], *more = [root stringByAppendingPathComponent:@"dimensions"];
    NSMutableArray *paths = [@[@"", @"DIM-1", @"DIM1"] mutableCopy], *dims = [NSMutableArray new];
    for (NSString *space in [fm contentsOfDirectoryAtPath:more error:nil]) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:[more stringByAppendingPathComponent:space] error:nil]) {
            [paths addObject:[NSString stringWithFormat:@"dimensions/%@/%@", space, name]];
        }
    }
    for (NSString *path in paths) {
        NSString *folder = [[root stringByAppendingPathComponent:path] stringByAppendingPathComponent:@"region"];
        NSMutableArray *regions = [NSMutableArray new];
        for (NSString *file in [fm contentsOfDirectoryAtPath:folder error:nil]) {
            if ([file hasPrefix:@"r."] && [file hasSuffix:@".mca"] &&
                [fm attributesOfItemAtPath:[folder stringByAppendingPathComponent:file] error:nil].fileSize > 8192) [regions addObject:file];
        }
        if (regions.count) [dims addObject:@{@"path": path, @"regions": regions}];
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
        if (![@[@"worldview.html", @"worldview.js", @"worldview-worker.js"] containsObject:name]) return nil;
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
        unsigned long long size = jar ? [NSFileManager.defaultManager attributesOfItemAtPath:jar error:nil].fileSize : 0;
        if (!query[@"at"]) return [self json:@{@"size": @(size), @"key": jar.lastPathComponent ?: @""}];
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
        return [NSData dataWithContentsOfFile:[world[@"path"] stringByAppendingPathComponent:query[@"p"]] options:NSDataReadingMappedIfSafe error:nil];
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
    [config setURLSchemeHandler:[CrystallWorldFiles new] forURLScheme:CWScheme];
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
    } else if ([action isEqual:@"photo"] && [body[@"data"] isKindOfClass:NSString.class]) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:body[@"data"] options:0];
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (image) UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:savedWithError:context:), NULL);
        else [self photoSaved:NO];
    }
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
