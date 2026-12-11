#import <WebKit/WebKit.h>
#import "authenticator/BaseAuthenticator.h"
#import "config.h"
#import "installer/FabricInstallViewController.h"
#import "installer/ForgeInstallViewController.h"
#import "installer/ModpackInstallViewController.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "LauncherProfileEditorViewController.h"
#import "PLProfiles.h"
#import "UIKit+hook.h"
#import "utils.h"

// Rows of the sidebar, in the order LauncherMenuViewController adds them
enum {
    CrystallSidebarRowBrowse = 1,
    CrystallSidebarRowProfiles = 2,
    CrystallSidebarRowSettings = 3
};

// WKUserContentController keeps its handlers alive; go through a weak link to avoid a cycle.
@interface CrystallWeakScriptHandler : NSObject<WKScriptMessageHandler>
@property(nonatomic, weak) id<WKScriptMessageHandler> target;
@end

@implementation CrystallWeakScriptHandler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface LauncherNewsViewController()<WKNavigationDelegate, WKScriptMessageHandler>
@property(nonatomic) WKWebView *webView;
@property(nonatomic) BOOL pageReady;
@end

@implementation LauncherNewsViewController

- (id)init {
    self = [super init];
    self.title = localize(@"Home", nil);
    return self;
}

- (NSString *)imageName {
    return @"MenuHome";
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    WKWebViewConfiguration *webConfig = [[WKWebViewConfiguration alloc] init];
    CrystallWeakScriptHandler *handler = [CrystallWeakScriptHandler new];
    handler.target = self;
    [webConfig.userContentController addScriptMessageHandler:handler name:@"crystall"];

    self.webView = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:webConfig];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.navigationDelegate = self;
    self.webView.opaque = NO;
    self.webView.backgroundColor = UIColor.clearColor;
    self.webView.scrollView.backgroundColor = UIColor.clearColor;
    // Let UIKit inset the content for the navigation bar and the bottom toolbar
    self.webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    self.webView.scrollView.showsHorizontalScrollIndicator = NO;
    self.webView.scrollView.alwaysBounceHorizontal = NO;
    [self.view addSubview:self.webView];
    // Keep the page out from under the sidebar (iOS 26 extends content beneath it)
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [self.webView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    // Built-in page, works offline. Its texts are in German and English.
    NSURL *homeURL = [NSBundle.mainBundle URLForResource:@"home" withExtension:@"html"];
    if (homeURL) {
        [self.webView loadFileURL:homeURL allowingReadAccessToURL:NSBundle.mainBundle.bundleURL];
    }

    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(setNeedsHomeRefresh)
        name:CrystallHomeNeedsRefreshNotification
        object:nil];

    if(!isJailbroken && getPrefBool(@"warnings.limited_ram_warn") && (roundf(NSProcessInfo.processInfo.physicalMemory / 0x1000000) < 3900)) {
        // "This device has a limited amount of memory available."
        [self showWarningAlert:@"limited_ram" hasPreference:YES exitWhenCompleted:NO];
    }

    self.navigationItem.leftBarButtonItem = self.splitViewController.displayModeButtonItem;
    self.navigationItem.rightBarButtonItem = [sidebarViewController drawAccountButton];
    self.navigationItem.leftItemsSupplementBackButton = true;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationItem.rightBarButtonItem = [sidebarViewController drawAccountButton];
    // Pick up changes made in the profile editor or installers; this also refreshes the page
    LauncherNavigationController *nav = (LauncherNavigationController *)self.navigationController;
    if ([nav respondsToSelector:@selector(reloadProfileList)]) {
        [nav reloadProfileList];
    }
    [self setNeedsHomeRefresh];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - Live data for the page

- (void)setNeedsHomeRefresh {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(pushHomeData) object:nil];
    [self performSelector:@selector(pushHomeData) withObject:nil afterDelay:0.15];
}

- (NSInteger)installedVersionCount {
    NSString *versionsPath = [NSString stringWithFormat:@"%s/versions", getenv("GAME_DIR")];
    NSInteger count = 0;
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:versionsPath error:nil]) {
        BOOL isDirectory = NO;
        NSString *path = [versionsPath stringByAppendingPathComponent:name];
        if ([NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isDirectory] && isDirectory) {
            count++;
        }
    }
    return count;
}

- (NSString *)defaultProfileIcon {
    static NSString *icon;
    if (!icon) {
        UIImage *image = [[UIImage imageNamed:@"DefaultProfile"] _imageWithSize:CGSizeMake(88, 88)];
        NSData *png = image ? UIImagePNGRepresentation(image) : nil;
        icon = png ? [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]] : @"";
    }
    return icon;
}

- (NSDictionary *)homeData {
    NSMutableDictionary *data = [NSMutableDictionary new];
    data[@"lang"] = currentLanguageCode();
    NSString *model = UIDevice.currentDevice.model;
    data[@"device"] = [model hasPrefix:@"iPad"] ? @"iPad" : ([model hasPrefix:@"iPhone"] ? @"iPhone" : model);

    NSString *profileName = PLProfiles.current.selectedProfileName;
    NSDictionary *profile = PLProfiles.current.selectedProfile;
    if (profile) {
        NSMutableDictionary *p = [NSMutableDictionary new];
        p[@"name"] = profile[@"name"] ?: profileName ?: @"";
        p[@"version"] = profile[@"lastVersionId"] ?: @"";
        NSString *icon = profile[@"icon"];
        p[@"icon"] = ([icon isKindOfClass:NSString.class] && [icon hasPrefix:@"data:image"]) ? icon : [self defaultProfileIcon];
        NSNumber *lastPlayed = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.lastPlayed"][profileName];
        if ([lastPlayed isKindOfClass:NSNumber.class]) {
            p[@"lastPlayed"] = @(lastPlayed.doubleValue * 1000.0);
        }
        data[@"profile"] = p;
    }

    // All profiles for the quick switch row, most recently played first
    NSMutableArray *list = [NSMutableArray new];
    NSDictionary *playedAll = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.lastPlayed"];
    NSDictionary *allProfiles = PLProfiles.current.profiles;
    for (NSString *key in allProfiles) {
        NSDictionary *item = allProfiles[key];
        if (![key isKindOfClass:NSString.class] || ![item isKindOfClass:NSDictionary.class]) continue;
        NSString *name = item[@"name"], *version = item[@"lastVersionId"], *icon = item[@"icon"];
        NSNumber *played = playedAll[key];
        [list addObject:@{
            @"key": key,
            @"name": ([name isKindOfClass:NSString.class] && name.length) ? name : key,
            @"version": [version isKindOfClass:NSString.class] ? version : @"",
            @"icon": ([icon isKindOfClass:NSString.class] && [icon hasPrefix:@"data:image"]) ? icon : [self defaultProfileIcon],
            @"selected": @([key isEqualToString:profileName]),
            @"played": [played isKindOfClass:NSNumber.class] ? played : @0
        }];
    }
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult order = [b[@"played"] compare:a[@"played"]];
        return order != NSOrderedSame ? order : [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    data[@"profiles"] = list;

    // Mods in the selected profile's game folder
    NSString *gameDir = [NSString stringWithFormat:@"%s/instances/%@/%@", getenv("AME_HOME"),
        getPrefObject(@"general.game_directory"), [PLProfiles resolveKeyForCurrentProfile:@"gameDir"]].stringByStandardizingPath;
    NSInteger mods = 0;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[gameDir stringByAppendingPathComponent:@"mods"] error:nil]) {
        if ([file.pathExtension.lowercaseString isEqualToString:@"jar"]) mods++;
    }
    data[@"mods"] = @(mods);

    // The signed-in account
    NSDictionary *auth = BaseAuthenticator.current.authData;
    NSString *user = auth[@"username"];
    if ([user isKindOfClass:NSString.class] && user.length) {
        BOOL demo = [user hasPrefix:@"Demo."];
        NSString *shown = demo ? [user substringFromIndex:5] : user;
        NSString *gamertag = auth[@"xboxGamertag"];
        NSMutableDictionary *account = [NSMutableDictionary new];
        account[@"name"] = shown;
        account[@"kind"] = demo ? @"demo" : ([gamertag isKindOfClass:NSString.class] ? @"microsoft" : @"local");
        if ([gamertag isKindOfClass:NSString.class] && [gamertag caseInsensitiveCompare:shown] != NSOrderedSame) {
            account[@"gamertag"] = gamertag;
        }
        data[@"account"] = account;
    }

    data[@"renderer"] = [PLProfiles resolveKeyForCurrentProfile:@"renderer"] ?: @"auto";
    data[@"memory"] = @{
        @"allocated": @(getPrefInt(@"java.allocated_memory")),
        @"total": @(NSProcessInfo.processInfo.physicalMemory / 1048576)
    };
    data[@"jit"] = @(isJITEnabled(false));
    data[@"counts"] = @{
        @"versions": @([self installedVersionCount]),
        @"profiles": @(PLProfiles.current.profiles.count)
    };
    id latest = getPrefObject(@"internal.latest_version");
    if ([latest isKindOfClass:NSDictionary.class]) {
        data[@"latest"] = latest;
    }
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"";
#ifdef CONFIG_COMMIT
    data[@"build"] = [NSString stringWithFormat:@"%@ · %s", version, CONFIG_COMMIT];
#else
    data[@"build"] = version;
#endif
    return data;
}

- (void)pushHomeData {
    if (!self.pageReady || !self.isViewLoaded) return;
    NSMutableDictionary *data = [self homeData].mutableCopy;
    if (![NSJSONSerialization isValidJSONObject:data]) {
        // Something odd came from the prefs; never let that crash the launcher
        [data removeObjectForKey:@"latest"];
        if (![NSJSONSerialization isValidJSONObject:data]) return;
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:data options:0 error:nil];
    if (!json) return;
    NSString *script = [NSString stringWithFormat:@"window.Crystall && window.Crystall.update(%@);",
        [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    [self.webView evaluateJavaScript:script completionHandler:nil];
}

#pragma mark - Buttons on the page

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:NSDictionary.class]) return;
    NSDictionary *body = message.body;
    NSString *action = body[@"action"];
    if (![action isKindOfClass:NSString.class]) return;
    LauncherNavigationController *nav = (LauncherNavigationController *)self.navigationController;

    if ([action isEqualToString:@"ready"]) {
        self.pageReady = YES;
        [self pushHomeData];
    } else if ([action isEqualToString:@"play"]) {
        [nav playFromHome];
    } else if ([action isEqualToString:@"switchProfile"]) {
        [self showProfilePickerFromRect:[self rectFromMessage:body]];
    } else if ([action isEqualToString:@"newProfile"]) {
        [self showNewProfileMenuFromRect:[self rectFromMessage:body]];
    } else if ([action isEqualToString:@"installMod"]) {
        [self openSidebarRow:CrystallSidebarRowBrowse];
    } else if ([action isEqualToString:@"controls"]) {
        [nav enterCustomControls];
    } else if ([action isEqualToString:@"profiles"]) {
        [self openSidebarRow:CrystallSidebarRowProfiles];
    } else if ([action isEqualToString:@"settings"]) {
        [self openSidebarRow:CrystallSidebarRowSettings];
    } else if ([action isEqualToString:@"selectProfile"]) {
        NSString *key = body[@"key"];
        if ([key isKindOfClass:NSString.class] && PLProfiles.current.profiles[key]) {
            [nav selectProfileNamed:key];
        }
    } else if ([action isEqualToString:@"account"]) {
        LauncherMenuViewController *menu = sidebarViewController;
        if (menu.accountButton) {
            [menu selectAccount:menu.accountButton];
        }
    } else if ([action isEqualToString:@"runJar"]) {
        [nav enterModInstaller];
    } else if ([action isEqualToString:@"sendLogs"]) {
        NSURL *log = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%s/latestlog.old.txt", getenv("AME_HOME")]];
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[log] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self.webView;
        share.popoverPresentationController.sourceRect = [self rectFromMessage:body];
        [self presentViewController:share animated:YES completion:nil];
    }
}

// The page sends document coordinates; turn them into a rect in the web view.
- (CGRect)rectFromMessage:(NSDictionary *)body {
    UIScrollView *scrollView = self.webView.scrollView;
    CGFloat zoom = scrollView.zoomScale > 0 ? scrollView.zoomScale : 1;
    CGRect rect = CGRectMake([body[@"x"] doubleValue] * zoom - scrollView.contentOffset.x,
                             [body[@"y"] doubleValue] * zoom - scrollView.contentOffset.y,
                             MAX(1, [body[@"w"] doubleValue] * zoom),
                             MAX(1, [body[@"h"] doubleValue] * zoom));
    return CGRectIntersectsRect(rect, self.webView.bounds) ? rect : CGRectMake(CGRectGetMidX(self.webView.bounds), CGRectGetMidY(self.webView.bounds), 1, 1);
}

- (void)openSidebarRow:(NSInteger)row {
    LauncherMenuViewController *menu = sidebarViewController;
    if (row >= [menu tableView:menu.tableView numberOfRowsInSection:0]) return;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:row inSection:0];
    [menu.tableView selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionNone];
    [menu tableView:menu.tableView didSelectRowAtIndexPath:indexPath];
}

- (void)presentSheet:(UIAlertController *)sheet fromRect:(CGRect)rect {
    sheet.popoverPresentationController.sourceView = self.webView;
    sheet.popoverPresentationController.sourceRect = rect;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showProfilePickerFromRect:(CGRect)rect {
    NSDictionary *profiles = PLProfiles.current.profiles;
    if (profiles.count == 0) {
        [self openSidebarRow:CrystallSidebarRowProfiles];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:localize(@"Profiles", nil)
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *selected = PLProfiles.current.selectedProfileName;
    for (NSString *key in profiles.allKeys) {
        NSString *title = profiles[key][@"name"] ?: key;
        if ([key isEqualToString:selected]) {
            title = [NSString stringWithFormat:@"✓ %@", title];
        }
        __weak LauncherNewsViewController *weakSelf = self;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [(LauncherNavigationController *)weakSelf.navigationController selectProfileNamed:key];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentSheet:sheet fromRect:rect];
}

- (void)presentNavigatedViewController:(UIViewController *)vc {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

// Same choices as the + button on the Profiles page
- (void)showNewProfileMenuFromRect:(CGRect)rect {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:localize(@"profile.title.create", nil)
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak LauncherNewsViewController *weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Vanilla" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        LauncherProfileEditorViewController *vc = [LauncherProfileEditorViewController new];
        vc.profile = @{@"name": @"", @"lastVersionId": @"latest-release"}.mutableCopy;
        [weakSelf presentNavigatedViewController:vc];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Fabric/Quilt" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf presentNavigatedViewController:[FabricInstallViewController new]];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Forge" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf presentNavigatedViewController:[ForgeInstallViewController new]];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Modpack" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf presentNavigatedViewController:[ModpackInstallViewController new]];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentSheet:sheet fromRect:rect];
}

#pragma mark - Alerts

-(void)showWarningAlert:(NSString *)key hasPreference:(BOOL)isPreferenced exitWhenCompleted:(BOOL)shouldExit {
    UIAlertController *warning = [UIAlertController
                                      alertControllerWithTitle:localize([NSString stringWithFormat:@"login.warn.title.%@", key], nil)
                                      message:localize([NSString stringWithFormat:@"login.warn.message.%@", key], nil)
                                      preferredStyle:UIAlertControllerStyleAlert];

    UIAlertAction *action;
    if(isPreferenced) {
        action = [UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction * action) {
            setPrefBool([NSString stringWithFormat:@"warnings.%@_warn", key], NO);
        }];
    } else if(shouldExit) {
        action = [UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction * action) {
            [UIApplication.sharedApplication performSelector:@selector(suspend)];
            usleep(100*1000);
            exit(0);
        }];
    } else {
        action = [UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil];
    }
    warning.popoverPresentationController.sourceView = self.view;
    warning.popoverPresentationController.sourceRect = self.view.bounds;
    [warning addAction:action];
    [self presentViewController:warning animated:YES completion:nil];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.pageReady = YES;
    [self pushHomeData];
}

- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
     if (navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        openLink(self, navigationAction.request.URL);
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

@end
