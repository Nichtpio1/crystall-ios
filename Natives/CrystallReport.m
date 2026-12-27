#import <WebKit/WebKit.h>
#import "authenticator/BaseAuthenticator.h"
#import "CrystallReport.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"

#include <sys/sysctl.h>
#include <sys/utsname.h>

static NSString *const Itself = @"Crystall"; // as in report.js

#pragma mark - Did the last run end by itself?

// A note lies in the data folder while Crystall is on the screen. Leaving it, closing it in the app switcher and every wanted end take the
// note away. One that is still there at the next start means that iOS ended the app or that it crashed.
static NSMutableDictionary *running; // what the note says
static NSDictionary *before;         // the note of the last run, if there was one
static BOOL active, over;

static NSString *InHome(NSString *name) { return [@(getenv("AME_HOME") ?: "") stringByAppendingPathComponent:name]; }
static NSString *NotePath(void) { return InHome(@".running.plist"); }

// Another one after every start of the device: an empty battery is no crash
static NSString *Boot(void) {
    char text[64] = {0};
    size_t size = sizeof(text) - 1;
    return sysctlbyname("kern.bootsessionuuid", text, &size, NULL, 0) == 0 ? @(text) : @"";
}

static void Write(void) {
    @synchronized (CrystallReport.class) {
        if (active && !over && running) [running writeToFile:NotePath() atomically:YES];
        else [NSFileManager.defaultManager removeItemAtPath:NotePath() error:nil];
    }
}

static NSString *Version(void) { return NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @""; }

@interface CrystallReportPage : UIViewController<WKNavigationDelegate, WKScriptMessageHandler>
@property(nonatomic) NSString *json, *log;
@property(nonatomic) WKWebView *page;
@end

@implementation CrystallReport

+ (void)start {
    NSDictionary *note = [NSDictionary dictionaryWithContentsOfFile:NotePath()];
    [NSFileManager.defaultManager removeItemAtPath:NotePath() error:nil];
    NSString *boot = Boot();
    // An update of Crystall closes it, too
    if ([note[@"app"] isEqual:Version()] && [note[@"boot"] isEqual:boot]) before = note;
    running = [@{@"game": Itself, @"version": @"", @"app": Version(), @"boot": boot} mutableCopy];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { active = YES; Write(); }];
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationWillTerminateNotification])
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) { active = NO; Write(); }];
}

+ (void)playing:(NSString *)game version:(NSString *)version {
    @synchronized (self) {
        running[@"game"] = game ?: (version ? @"" : Itself); // empty: Minecraft: Java Edition
        running[@"version"] = version ?: @"";
    }
    Write();
}

+ (void)ended {
    over = YES;
    Write();
}

#pragma mark - What a report says

// The beginning says which mods there are, the end what went wrong
static NSString *Log(NSString *path) {
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    NSMutableData *log = [NSMutableData new];
    unsigned long long size = 0, head = 256 << 10, tail = 1536 << 10;
    if ([file seekToEndReturningOffset:&size error:nil] && size) {
        [file seekToOffset:0 error:nil];
        NSData *part = [file readDataUpToLength:(NSUInteger)(size > head + tail ? head : size) error:nil];
        if (part) [log appendData:part];
        if (size > head + tail) {
            [log appendData:[@"\n\n(...)\n\n" dataUsingEncoding:NSUTF8StringEncoding]];
            [file seekToOffset:size - tail error:nil];
            part = [file readDataUpToLength:(NSUInteger)tail error:nil];
            if (part) [log appendData:part];
        }
    }
    [file closeAndReturnError:nil];
    // Cut in the middle of a letter it would not be UTF-8 any more
    return [[NSString alloc] initWithData:log encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:log encoding:NSISOLatin1StringEncoding] ?: @"";
}

+ (NSString *)gameLogPath {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"bcd-log.txt"];
}

// log: the file of Java and of Crystall itself. report.js takes private things out before anything is sent
+ (void)info:(NSDictionary *)more log:(NSString *)path then:(void (^)(NSString *json))then {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *log = Log(path), *gameLog = Log(self.gameLogPath);
        struct utsname name;
        uname(&name);
        NSString *machine = @(name.machine);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableArray *names = [NSMutableArray new];
            NSDictionary *auth = BaseAuthenticator.current.authData;
            for (NSString *key in @[@"username", @"xboxGamertag"]) if ([auth[key] isKindOfClass:NSString.class]) [names addObject:auth[key]];
            BOOL pad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
            id jit = getPrefObject(@"debug.jit_method");
            // In there Crystall's own helper cannot run, whatever the setting says
            if (getenv("LC_HOME_PATH")) jit = [NSString stringWithFormat:@"%@ in LiveContainer", [jit isEqual:@"nojit"] ? jit : @"stikdebug"];
            id renderer = [PLProfiles resolveKeyForCurrentProfile:@"renderer"];
            NSMutableDictionary *info = [@{
                @"platform": pad ? @"ipad" : @"iphone",
                @"device": machine,
                @"os": [NSString stringWithFormat:@"%@ %@, JIT: %@", pad ? @"iPadOS" : @"iOS", UIDevice.currentDevice.systemVersion, [jit isKindOfClass:NSString.class] ? jit : @"?"],
                @"app": Version(), @"lang": currentLanguageCode() ?: @"en",
                @"renderer": [renderer isKindOfClass:NSString.class] ? renderer : @"auto",
                @"log": log, @"gameLog": gameLog, @"names": names
            } mutableCopy];
            [info addEntriesFromDictionary:more];
            NSData *json = [NSJSONSerialization dataWithJSONObject:info options:0 error:nil];
            if (json) then([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]);
        });
    });
}

// The game ends the app, so its log is the one of the last start
+ (void)info:(void (^)(NSString *json))then { [self info:@{} log:InHome(@"latestlog.old.txt") then:then]; }

#pragma mark - The reports of this device

static NSString *const Sent = @"crystall.reports";

+ (NSArray *)sent { return [NSUserDefaults.standardUserDefaults arrayForKey:Sent] ?: @[]; }

+ (void)keep:(id)one {
    if (![one isKindOfClass:NSArray.class] || [one count] != 2 || ![one[0] isKindOfClass:NSNumber.class] || ![one[1] isKindOfClass:NSString.class]) return;
    NSArray *all = [self.sent arrayByAddingObject:one];
    if (all.count > 20) all = [all subarrayWithRange:NSMakeRange(all.count - 20, 20)];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:Sent];
}

+ (void)forget:(id)number {
    NSArray *left = [self.sent filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *one, NSDictionary *b) { return ![one.firstObject isEqual:number]; }]];
    [NSUserDefaults.standardUserDefaults setObject:left forKey:Sent];
}

#pragma mark - The report on its own

+ (void)open:(NSDictionary *)more log:(NSString *)path {
    [self info:more log:path then:^(NSString *json) {
        CrystallReportPage *page = [CrystallReportPage new];
        page.json = json;
        page.log = [more[@"game"] length] && ![more[@"game"] isEqual:Itself] ? self.gameLogPath : path;
        page.modalPresentationStyle = UIModalPresentationPageSheet;
        page.modalInPresentation = YES; // what was typed is not lost by a swipe: the page has a Close button
        [currentVC() presentViewController:page animated:YES completion:nil];
    }];
}

+ (void)openForMinecraft {
    [self open:@{@"crashed": @YES, @"version": running[@"version"] ?: @""} log:InHome(@"latestlog.txt")];
}

+ (void)openForGame:(NSString *)title { [self open:@{@"game": title} log:InHome(@"latestlog.txt")]; }

+ (void)ask:(NSString *)name then:(void (^)(void))then {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:localize(@"crystall.report.ask", nil), name]
        message:localize(@"crystall.report.ask.text", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.report.later", nil) style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *report = [UIAlertAction actionWithTitle:localize(@"crystall.report", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { then(); }];
    [alert addAction:report];
    alert.preferredAction = report;
    [currentVC() presentViewController:alert animated:YES completion:nil];
}

+ (void)askForGame:(NSString *)title {
    [self ask:title then:^{ [self open:@{@"game": title, @"crashed": @YES} log:InHome(@"latestlog.txt")]; }];
}

+ (void)askAfterCrash {
    NSDictionary *note = before;
    before = nil;
    if (!note) return;
    NSString *game = [note[@"game"] isKindOfClass:NSString.class] ? note[@"game"] : Itself, *version = [note[@"version"] isKindOfClass:NSString.class] ? note[@"version"] : @"";
    NSLog(@"[Report] The last run closed by itself: %@ %@", game.length ? game : @"Minecraft", version);
    [self ask:game.length ? game : @"Minecraft" then:^{
        [self open:@{@"game": game, @"version": version, @"crashed": @YES} log:InHome(@"latestlog.old.txt")];
    }];
}

// The engine writes how a session of the game ended ("[autotune] Minecraft Legends: crashed at stage 2 after 211 s")
+ (BOOL)gameCrashedSince:(unsigned long long)place {
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:self.gameLogPath];
    unsigned long long size = 0, most = 4 << 20;
    if (![file seekToEndReturningOffset:&size error:nil] || size <= place) return NO;
    [file seekToOffset:MAX(place, size > most ? size - most : 0) error:nil];
    NSData *data = [file readDataUpToLength:(NSUInteger)most error:nil];
    [file closeAndReturnError:nil];
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] : @"";
    // Not the result of an earlier run, which the engine works out when it starts
    NSRegularExpression *search = [NSRegularExpression regularExpressionWithPattern:
        @"\\[autotune\\] [^\\n]{1,80}: (?:crashed|hung) at stage [^\\n]*\\n(?![\\s\\S]{0,3000}the unfinished session's analysis)" options:0 error:nil];
    return [search firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
}

@end

@implementation CrystallReportPage

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.secondarySystemBackgroundColor;
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    [config.userContentController addScriptMessageHandler:self name:@"report"];
    self.page = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
    self.page.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.page.opaque = NO;
    self.page.backgroundColor = UIColor.clearColor;
    self.page.navigationDelegate = self;
    [self.view addSubview:self.page];
    NSURL *url = [NSBundle.mainBundle URLForResource:@"report" withExtension:@"html"];
    if (url) [self.page loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.beingDismissed) [self.page.configuration.userContentController removeScriptMessageHandlerForName:@"report"];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [webView evaluateJavaScript:[NSString stringWithFormat:@"start(%@);", self.json] completionHandler:nil];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    decide(action.request.URL.isFileURL ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if ([message.body isKindOfClass:NSDictionary.class]) [CrystallReport keep:message.body[@"keep"]];
    else if ([message.body isEqual:@"close"]) [self dismissViewControllerAnimated:YES completion:nil];
    else if ([message.body isEqual:@"share"]) {
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:self.log]] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self.view;
        share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
        [self presentViewController:share animated:YES completion:nil];
    }
}

@end
