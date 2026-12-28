// Visits every menu of the launcher in Apple's simulator, upright and sideways, so scripts/ui_test.sh can take a picture of
// each at the size of a phone. Never part of the app. Also says what does not fit: a control outside the screen, a cut-off text.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import "AppDelegate.h"
#import "AccountListViewController.h"
#import "ContentBrowserViewController.h"
#import "CrystallFocusStyle.h"
#import "CrystallGames.h"
#import "CrystallJavaDownloader.h"
#import "CrystallLoadingView.h"
#import "CrystallBenchmark.h"
#import "CrystallCloud.h"
#import "CrystallPC.h"
#import "CrystallPCPage.h"
#import "CrystallShare.h"
#import "CrystallSkins.h"
#import "CrystallWorldViewer.h"
#import "CrystallStartup.h"
#import "CrystallWatch.h"
#import "CustomControlsViewController.h"
#import "FileListViewController.h"
#import "FolderBrowserViewController.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"
#import "LauncherPrefContCfgViewController.h"
#import "LauncherPrefGameDirViewController.h"
#import "LauncherPrefManageJREViewController.h"
#import "LauncherProfileEditorViewController.h"
#import "LauncherProfilesViewController.h"
#import "PLProfiles.h"
#import "SurfaceViewController.h"
#import "UIKit+hook.h"
#import "installer/FabricInstallViewController.h"
#import "installer/ForgeInstallViewController.h"
#import "installer/ModpackInstallViewController.h"
#import "customcontrols/ControlButton.h"
#import "utils.h"

void init_setupHomeDirectory(void), init_setupMultiDir(void), init_setupAccounts(void), init_setupCustomControls(void), init_hookUIKitConstructor(void);

static NSString *out;

static void Main(void (^what)(void)) {
    dispatch_sync(dispatch_get_main_queue(), ^{
        @try { what(); } @catch (NSException *e) { fprintf(stderr, "UITEST exception %s\n", e.description.UTF8String); }
    });
}

static UIViewController *Top(void) {
    UIViewController *top = UIWindow.mainWindow.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    return top;
}

static BOOL Scrolls(UIView *view, BOOL sideways) {
    for (UIView *v = view.superview; v; v = v.superview) if ([v isKindOfClass:UIScrollView.class]) {
        UIScrollView *s = (id)v;
        if (sideways ? s.contentSize.width > s.bounds.size.width + 1 : s.contentSize.height > s.bounds.size.height - s.adjustedContentInset.top - s.adjustedContentInset.bottom - 1) return YES;
    }
    return NO;
}

static void Look(UIView *view, NSMutableArray *bad) {
    if (view.hidden || view.alpha < 0.05 || [view isKindOfClass:WKWebView.class] || [NSStringFromClass(view.class) containsString:@"Keyboard"]) return;
    UIWindow *window = view.window;
    CGRect here = [view convertRect:view.bounds toView:nil], all = window.bounds;
    NSString *name = [view isKindOfClass:UILabel.class] ? [(UILabel *)view text] : [view isKindOfClass:UIButton.class] ? [(UIButton *)view currentTitle] ?: view.accessibilityLabel : view.accessibilityLabel;
    BOOL text = [view isKindOfClass:UILabel.class] && name.length, control = [view isKindOfClass:UIControl.class] && here.size.width > 1;
    if (text || control) {
        BOOL gone = !CGRectIntersectsRect(here, all);
        if (!gone && (CGRectGetMinX(here) < -2 || CGRectGetMaxX(here) > all.size.width + 2) && !Scrolls(view, YES)) [bad addObject:[NSString stringWithFormat:@"beside the screen: %@ \"%@\" %@", view.class, name, NSStringFromCGRect(here)]];
        if (CGRectGetMaxY(here) > all.size.height + 2 && !Scrolls(view, NO) && CGRectGetMinX(here) < all.size.width && CGRectGetMaxX(here) > 0) [bad addObject:[NSString stringWithFormat:@"below the screen: %@ \"%@\" %@", view.class, name, NSStringFromCGRect(here)]];
        if (text && !gone) {
            UILabel *label = (id)view;
            CGSize need = [label sizeThatFits:CGSizeMake(label.numberOfLines == 1 ? CGFLOAT_MAX : label.bounds.size.width, CGFLOAT_MAX)];
            CGFloat least = label.adjustsFontSizeToFitWidth ? MAX(label.minimumScaleFactor, 0.3) : 1;
            if (label.numberOfLines == 1 ? need.width * least > label.bounds.size.width + 1.5 : need.height * least > label.bounds.size.height + 3) [bad addObject:[NSString stringWithFormat:@"cut off: \"%@\" has %.0f x %.0f, needs %.0f x %.0f", name, label.bounds.size.width, label.bounds.size.height, need.width, need.height]];
        }
    }
    for (UIView *sub in view.subviews) Look(sub, bad);
}

// The script outside takes the picture and removes the file
static void Shot(NSString *name, double wait) {
    usleep((useconds_t)(wait * 1e6));
    Main(^{
        NSMutableArray *bad = [NSMutableArray new];
        for (UIWindow *w in UIWindow.mainWindow.windowScene.windows) if (!w.hidden) Look(w, bad);
        CGSize size = UIWindow.mainWindow.bounds.size;
        NSString *file = [NSString stringWithFormat:@"%@-%@", size.width > size.height ? @"wide" : @"tall", name];
        for (NSString *b in [NSOrderedSet orderedSetWithArray:bad]) fprintf(stderr, "UITEST %s %s\n", file.UTF8String, [b stringByReplacingOccurrencesOfString:@"\n" withString:@" / "].UTF8String);
        [file writeToFile:[out stringByAppendingPathComponent:@"ready.tmp"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        rename([out stringByAppendingPathComponent:@"ready.tmp"].fileSystemRepresentation, [out stringByAppendingPathComponent:@"ready"].fileSystemRepresentation);
    });
    for (int i = 0; i < 1500 && access([out stringByAppendingPathComponent:@"ready"].fileSystemRepresentation, F_OK) == 0; i++) usleep(20000);
}

static void Close(void) {
    Main(^{ [UIWindow.mainWindow.rootViewController dismissViewControllerAnimated:NO completion:nil]; });
    usleep(400000);
}

static void Present(UIViewController *(^make)(void), BOOL inNav) {
    Main(^{
        UIViewController *vc = make();
        if (!vc) return;
        [Top() presentViewController:inNav ? [[UINavigationController alloc] initWithRootViewController:vc] : vc animated:NO completion:nil];
    });
}

// Lists that are longer than the screen: also their middle and end
static void Down(NSString *name, UIScrollView *(^find)(void)) {
    for (int page = 2; page < 9; page++) {
        __block BOOL more = NO;
        Main(^{
            UIScrollView *s = find();
            CGFloat last = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.size.height, at = s.contentOffset.y;
            if (!s || at >= last - 4) return;
            more = YES;
            [s setContentOffset:CGPointMake(0, MIN(last, at + (s.bounds.size.height - s.adjustedContentInset.top - s.adjustedContentInset.bottom) * 0.9)) animated:NO];
        });
        if (!more) return;
        Shot([NSString stringWithFormat:@"%@-%d", name, page], 1);
    }
}

static UIScrollView *FirstList(UIView *in) {
    if ([in isKindOfClass:WKWebView.class]) return [(WKWebView *)in scrollView];
    if ([in isKindOfClass:UIScrollView.class] && ![in isKindOfClass:UITextView.class]) return (id)in;
    for (UIView *sub in in.subviews) { UIScrollView *found = FirstList(sub); if (found) return found; }
    return nil;
}

static UIView *WithTitle(UIView *in, NSString *title) {
    if ([in isKindOfClass:UIButton.class] && ([[(UIButton *)in currentTitle] isEqualToString:title] || [in.accessibilityLabel isEqualToString:title])) return in;
    for (UIView *sub in in.subviews) { UIView *found = WithTitle(sub, title); if (found) return found; }
    return nil;
}

#pragma mark The startup of Steam streaming

static UIImage *Plate(int number) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(640, 360)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithHue:number / 12.0 saturation:0.6 brightness:0.8 alpha:1] setFill];
        [context fillRect:CGRectMake(0, 0, 640, 360)];
        [[NSString stringWithFormat:@"My own %d", number] drawAtPoint:CGPointMake(120, 130) withAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:80], NSForegroundColorAttributeName: UIColor.whiteColor}];
    }];
}

static NSURL *Temporary(NSString *name) {
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return file;
}

static NSURL *MakeGif(void) {
    NSURL *file = Temporary(@"mine.gif");
    CGImageDestinationRef gif = CGImageDestinationCreateWithURL((__bridge CFURLRef)file, (__bridge CFStringRef)UTTypeGIF.identifier, 6, NULL);
    for (int i = 0; i < 6; i++) CGImageDestinationAddImage(gif, Plate(i).CGImage, (__bridge CFDictionaryRef)@{(id)kCGImagePropertyGIFDictionary: @{(id)kCGImagePropertyGIFDelayTime: @0.3}});
    CGImageDestinationFinalize(gif);
    CFRelease(gif);
    return file;
}

static NSURL *MakeVideo(AVVideoCodecType codec) {
    NSURL *file = Temporary([codec isEqualToString:AVVideoCodecTypeH264] ? @"mine.mov" : @"photos.mov");
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:file fileType:AVFileTypeQuickTimeMovie error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{AVVideoCodecKey: codec, AVVideoWidthKey: @640, AVVideoHeightKey: @360}];
    AVAssetWriterInputPixelBufferAdaptor *frames = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
        sourcePixelBufferAttributes:@{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA), (id)kCVPixelBufferWidthKey: @640, (id)kCVPixelBufferHeightKey: @360}];
    [writer addInput:input];
    [writer startWriting];
    [writer startSessionAtSourceTime:kCMTimeZero];
    for (int i = 0; i < 50; i++) {
        for (int w = 0; w < 200 && !input.readyForMoreMediaData; w++) usleep(10000);
        CVPixelBufferRef buffer = NULL;
        CVPixelBufferCreate(NULL, 640, 360, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)@{(id)kCVPixelBufferIOSurfacePropertiesKey: @{}}, &buffer);
        CVPixelBufferLockBaseAddress(buffer, 0);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(buffer), 640, 360, 8, CVPixelBufferGetBytesPerRow(buffer), space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGContextDrawImage(context, CGRectMake(0, 0, 640, 360), Plate(i / 10).CGImage);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        [frames appendPixelBuffer:buffer withPresentationTime:CMTimeMake(i, 10)];
        CVPixelBufferRelease(buffer);
    }
    [input markAsFinished];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
    if (writer.status != AVAssetWriterStatusCompleted) fprintf(stderr, "UITEST the test cannot make a video: %s\n", writer.error.description.UTF8String);
    return file;
}

// Runs the chosen one as the button does, with a picture on the way, and says when it does not go away by itself
static void WatchStartup(CrystallStartupKind kind, NSString *shot, double wait, double longest) {
    __block BOOL there = NO;
    __block UIViewController *page = nil;
    Main(^{
        [NSUserDefaults.standardUserDefaults setInteger:kind forKey:@"crystall.stream.startup"];
        page = Top();
        [CrystallStartup watchOn:page];
        there = page.presentedViewController != nil;
    });
    if (!there) fprintf(stderr, "UITEST startup %d does not start\n", (int)kind);
    if (shot) Shot(shot, wait);
    for (double t = 0; there && t < longest; t += 0.2) {
        usleep(200000);
        Main(^{ there = page.presentedViewController != nil; });
    }
    if (there) fprintf(stderr, "UITEST startup %d does not end\n", (int)kind);
    Main(^{ if (page.presentedViewController) [page dismissViewControllerAnimated:NO completion:nil]; });
    usleep(300000);
}

static void Startup(void) {
    __block CrystallStartup *cable = nil;
    Main(^{
        [NSUserDefaults.standardUserDefaults setInteger:CrystallStartupCable forKey:@"crystall.stream.startup"];
        cable = [CrystallStartup chosen];
        cable.words = @"Connecting to DESKTOP-GAMES…";
        cable.frame = Top().view.bounds;
        [Top().view addSubview:cable];
        [cable play];
    });
    sleep(5);
    NSArray<NSNumber *> *moments = @[@1.7, @4.4, @5.3, @5.8, @3.6];
    for (int i = 0; i < 5; i++) {
        Main(^{
            cable.backgroundColor = UIColor.clearColor;
            NSString *still = [NSString stringWithFormat:@"run++; now.linked = %@; now.failed = %@; draw(%@); 1", i < 4 ? @"4.13" : @"undefined", i < 4 ? @"undefined" : @"3.2", moments[i]];
            for (UIView *v in cable.subviews) if ([v isKindOfClass:WKWebView.class]) [(WKWebView *)v evaluateJavaScript:still completionHandler:^(id result, NSError *error) {
                if (error) fprintf(stderr, "UITEST cable: %s\n", error.description.UTF8String);
            }];
        });
        Shot([NSString stringWithFormat:@"19-cable-%d", i + 1], 1);
    }
    Main(^{ [cable removeFromSuperview]; });
    WatchStartup(CrystallStartupCable, nil, 0, 25);
    WatchStartup(CrystallStartupController, nil, 0, 25);
    NSURL *broken = Temporary(@"broken.mp4");
    [@"no video" writeToURL:broken atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSArray<NSURL *> *mine = @[MakeGif(), MakeVideo(AVVideoCodecTypeH264)];
    for (NSURL *file in mine) {
        NSString *problem = [CrystallStartup useFile:file];
        if (problem) fprintf(stderr, "UITEST own %s: %s\n", file.lastPathComponent.UTF8String, problem.UTF8String);
        WatchStartup(CrystallStartupOwn, [@"19-own-" stringByAppendingString:file.pathExtension], 2, 30);
    }
    if (![CrystallStartup useFile:broken]) fprintf(stderr, "UITEST a broken video is taken\n");
    if (!CrystallStartup.hasOwnFile) fprintf(stderr, "UITEST a broken video takes the good one away\n");
}

// Worlds in iCloud with an ordinary folder in its place, and one simulator that plays both devices
static void Cloud(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *folder = [out stringByAppendingPathComponent:@"Drive"], *inside = [folder stringByAppendingPathComponent:@"Crystall Worlds"];
    NSString *saves = [@(getenv("GAME_DIR")) stringByAppendingPathComponent:@"saves"].stringByStandardizingPath, *world = [saves stringByAppendingPathComponent:@"Cloud world"];
    NSString *file = [world stringByAppendingPathComponent:@"region/r.0.0.mca"], *number = @"0A0A0A0A-1111-2222-3333-444444444444", *home = [@(getenv("AME_HOME")) stringByAppendingString:@"/"];
    void (^put)(NSString *) = ^(NSString *text) {
        [fm createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [@"level" writeToFile:[world stringByAppendingPathComponent:@"level.dat"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    };
    NSString *(^has)(void) = ^{ return [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil]; };
    NSDictionary *(^link)(void) = ^{ return (NSDictionary *)[defaults dictionaryForKey:@"crystall.cloud.worlds"][number]; };
    NSArray *(^zips)(void) = ^{ return [[fm contentsOfDirectoryAtPath:inside error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF ENDSWITH '.zip'"]]; };
    void (^expect)(BOOL, NSString *) = ^(BOOL ok, NSString *what) { fprintf(stderr, "UITEST cloud %s %s: %s, %s, %s\n", ok ? "ok" : "FAILED", what.UTF8String, has().UTF8String, link().description.UTF8String, zips().description.UTF8String); };
    void (^sync)(void) = ^{ Main(^{ [CrystallCloud sync]; }); sleep(3); };
    [fm removeItemAtPath:folder error:nil];
    [fm removeItemAtPath:world error:nil];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [defaults setObject:[[NSURL fileURLWithPath:folder isDirectory:YES] bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil] forKey:@"crystall.cloud.folder"];
    put(@"one");
    NSString *path = [world hasPrefix:home] ? [world substringFromIndex:home.length] : world;
    [defaults setObject:@{number: @{@"path": path, @"rev": @0, @"stamp": @""}} forKey:@"crystall.cloud.worlds"];
    Main(^{ [CrystallCloud openFrom:Top()]; });
    sleep(3);
    expect(zips().count == 1 && [link()[@"rev"] intValue] == 1, @"put");
    __block BOOL on = NO;
    Main(^{
        for (NSDictionary *one in [[(UINavigationController *)Top() topViewController] valueForKey:@"here"]) if ([one[@"name"] isEqual:@"Cloud world"]) on = [one[@"id"] isEqual:number];
    });
    expect(on, @"switch on");
    Shot(@"13-cloud", 1);
    NSDictionary *first = link();
    // The other device: nothing here yet, one tap brings it
    [fm removeItemAtPath:world error:nil];
    [defaults setObject:@{} forKey:@"crystall.cloud.worlds"];
    sync();
    Shot(@"13-cloud-there", 1);
    Main(^{
        UITableViewController *page = (id)[(UINavigationController *)Top() topViewController];
        if ([page.tableView numberOfSections] == 3) [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];
    });
    sleep(3);
    expect([has() isEqual:@"one"] && [link()[@"rev"] intValue] == 1, @"take");
    sleep(1);
    put(@"two!");
    sync();
    expect(zips().count == 1 && [link()[@"rev"] intValue] == 2, @"put again");
    // Back on the first one, which has not played since
    put(@"one");
    NSMutableDictionary *old = first.mutableCopy;
    Main(^{ [CrystallCloud sync]; });
    sleep(1);
    sleep(2); // that was the third version, from here
    expect(zips().count == 1 && [link()[@"rev"] intValue] == 3, @"put a third time");
    put(@"played here too");
    old[@"rev"] = @2;
    [defaults setObject:@{number: old} forKey:@"crystall.cloud.worlds"];
    sync();
    NSUInteger both = [[fm contentsOfDirectoryAtPath:saves error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'Cloud world'"]].count;
    expect(both == 2 && [has() isEqual:@"one"] && [link()[@"rev"] intValue] == 3, @"both played");
    Shot(@"13-cloud-both", 1);
    Close();
    for (NSString *one in [fm contentsOfDirectoryAtPath:saves error:nil]) if ([one hasPrefix:@"Cloud world"]) [fm removeItemAtPath:[saves stringByAppendingPathComponent:one] error:nil];
    [defaults removeObjectForKey:@"crystall.cloud.worlds"];
    [defaults removeObjectForKey:@"crystall.cloud.folder"];
}

static void Visit(BOOL deep) {
    LauncherNavigationController *(^content)(void) = ^{ return (LauncherNavigationController *)[(UISplitViewController *)UIWindow.mainWindow.rootViewController viewControllers].lastObject; };
    LauncherMenuViewController *(^menu)(void) = ^{ return (LauncherMenuViewController *)[(UINavigationController *)[(UISplitViewController *)UIWindow.mainWindow.rootViewController viewControllers].firstObject viewControllers].firstObject; };
    UIScrollView *(^page)(void) = ^{ return FirstList(content().topViewController.view); };
    UIScrollView *(^top)(void) = ^{ UIViewController *t = Top(); return FirstList([t isKindOfClass:UINavigationController.class] ? [(UINavigationController *)t topViewController].view : t.view); };
    Shot(@"01-home", 3);
    Down(@"01-home", page);
    Main(^{ [(UISplitViewController *)UIWindow.mainWindow.rootViewController showColumn:UISplitViewControllerColumnPrimary]; });
    Shot(@"02-sidebar", 1);
    __block NSArray *rows;
    Main(^{ rows = [menu() valueForKey:@"options"]; });
    int number = 3;
    for (NSUInteger i = 1; i < rows.count; i++) {
        LauncherMenuCustomItem *item = rows[i];
        if (item.action) continue;
        Main(^{
            NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
            [menu() tableView:menu().tableView didSelectRowAtIndexPath:path];
            [(UISplitViewController *)UIWindow.mainWindow.rootViewController hideColumn:UISplitViewControllerColumnPrimary];
        });
        NSString *name = [NSString stringWithFormat:@"%02d-%@", number++, [NSStringFromClass(item.vcArray.firstObject.class) stringByReplacingOccurrencesOfString:@"ViewController" withString:@""]];
        Shot(name, i == 1 ? 6 : 1.2);
        if ([item.vcArray.firstObject isKindOfClass:LauncherPreferencesViewController.class]) Main(^{
            PLPrefTableViewController *p = (id)content().topViewController;
            for (NSUInteger s = 0; s < p.prefSectionsVisibility.count; s++) p.prefSectionsVisibility[s] = @YES;
            [p.tableView reloadData];
        });
        Down(name, page);
    }
    Main(^{ [CrystallSkins openFrom:Top()]; });
    Shot(@"12-skins", 15);
    Close();
    Main(^{ [CrystallCloud openFrom:Top()]; });
    Shot(@"13-cloud-start", 1.5);
    Close();
    Cloud();
    // What Home opens for other devices
    Main(^{ [CrystallWatch openFrom:Top()]; });
    Shot(@"15-watch", 1.5);
    Close();
    Main(^{ [CrystallShare openFrom:Top()]; });
    Shot(@"15-share-start", 1.5);
    Main(^{ [CrystallPC invite:nil]; });
    Shot(@"15-share-code", 3);
    Down(@"15-share-code", top);
    Main(^{ [CrystallPC endInvite]; });
    Close();
    Main(^{ [CrystallWatch openWorldsFrom:Top()]; });
    Shot(@"16-worlds", 1.5);
    Close();
    Main(^{ [CrystallPCPage openFrom:Top()]; });
    Shot(@"17-pc", 1.5);
    Down(@"17-pc", top);
    Close();
    // The startup of Steam streaming: the page, the cable at four moments, and a picture of one's own
    Main(^{ [NSUserDefaults.standardUserDefaults setInteger:CrystallStartupOwn forKey:@"crystall.stream.startup"]; });
    Present(^{ return [CrystallGames steamPage]; }, YES);
    Shot(@"19-steam", 2);
    Down(@"19-steam", top);
    Startup();
    Close();
    Main(^{ [CrystallBenchmark openFrom:Top()]; });
    Shot(@"18-benchmark", 1.5);
    Down(@"18-benchmark", top);
    Close();
    // What the settings and the versions open
    struct { const char *name; __unsafe_unretained Class class; BOOL nav; } more[] = {
        {"20-accounts", AccountListViewController.class, YES}, {"21-focus-style", CrystallFocusStyleViewController.class, YES},
        {"22-buttons", LauncherPrefContCfgViewController.class, YES}, {"23-folders", LauncherPrefGameDirViewController.class, YES},
        {"24-java", LauncherPrefManageJREViewController.class, YES}, {"25-java-download", CrystallJavaDownloadViewController.class, YES},
        {"26-fabric", FabricInstallViewController.class, YES}, {"27-forge", ForgeInstallViewController.class, YES}, {"28-modpack", ModpackInstallViewController.class, YES},
    };
    for (int i = 0; i < (int)(sizeof(more) / sizeof(*more)); i++) {
        Class class = more[i].class;
        BOOL nav = more[i].nav;
        NSString *name = @(more[i].name);
        Present(^UIViewController *{ return [class new]; }, nav);
        Shot(name, i >= 5 ? 4 : 1);
        Down(name, top);
        Close();
    }
    Present(^UIViewController *{
        LauncherProfileEditorViewController *vc = [LauncherProfileEditorViewController new];
        vc.profile = PLProfiles.current.profiles.allValues.firstObject.mutableCopy;
        return vc;
    }, YES);
    Shot(@"30-version-editor", 1);
    Down(@"30-version-editor", top);
    // Its version chooser, where the keyboard is
    Main(^{
        UIView *t = [(UINavigationController *)Top() topViewController].view;
        UITableView *table = (id)FirstList(t);
        for (UITableViewCell *cell in table.visibleCells) if ([cell.accessoryView isKindOfClass:UITextField.class] && [(UITextField *)cell.accessoryView inputView]) { [cell.accessoryView becomeFirstResponder]; break; }
    });
    Shot(@"31-version-chooser", 1.5);
    Close();
    Main(^{ [FolderBrowserViewController presentForPath:@(getenv("GAME_DIR"))]; });
    Shot(@"32-files", 1);
    Close();
    Present(^UIViewController *{
        CustomControlsViewController *vc = [CustomControlsViewController new];
        vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
        vc.getDefaultCtrl = ^{ return (NSString *)getPrefObject(@"control.default_ctrl"); };
        vc.setDefaultCtrl = ^(NSString *name) {};
        return vc;
    }, NO);
    Shot(@"33-touch-editor", 1.5);
    Main(^{
        CustomControlsViewController *vc = (id)Top();
        CCMenuViewController *edit = [CCMenuViewController new];
        for (UIView *v in vc.ctrlView.subviews) if ([v isKindOfClass:ControlButton.class]) { edit.targetButton = (id)v; break; }
        edit.modalPresentationStyle = UIModalPresentationOverFullScreen;
        edit.preferredContentSize = vc.view.frame.size;
        [vc presentViewController:edit animated:NO completion:nil];
    });
    Shot(@"34-touch-button", 1);
    Down(@"34-touch-button", top);
    Close();
    // The loading screen and the game with its controls and its menu; Java itself is not started
    __block SurfaceViewController *game = nil;
    __block UIViewController *before = nil;
    Main(^{
        before = UIWindow.mainWindow.rootViewController;
        game = [[SurfaceViewController alloc] initWithMetadata:@{@"id": @"1.21.11"}];
        UIWindow.mainWindow.rootViewController = game;
    });
    Shot(@"40-loading", 3);
    Main(^{
        for (UIView *v in [game.view.subviews arrayByAddingObjectsFromArray:game.rootView.subviews]) if ([v isKindOfClass:CrystallLoadingView.class]) [v removeFromSuperview];
    });
    Shot(@"41-game", 0.6);
    Main(^{ [game actionOpenNavigationMenu]; });
    Shot(@"42-game-menu", 1.2);
    Main(^{ UIWindow.mainWindow.rootViewController = before; });
    usleep(500000);
    Main(^{ // back to Home for the other direction
        [menu() tableView:menu().tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        [(UISplitViewController *)UIWindow.mainWindow.rootViewController hideColumn:UISplitViewControllerColumnPrimary];
    });
}

static void Turn(UIInterfaceOrientationMask to) {
    Main(^{
        if (@available(iOS 16.0, *)) {
            [UIWindow.mainWindow.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:to] errorHandler:^(NSError *e) {
                fprintf(stderr, "UITEST cannot turn: %s\n", e.localizedDescription.UTF8String);
            }];
        }
    });
    sleep(2);
}

@interface SurfaceViewController (UITest)
@end
@implementation SurfaceViewController (UITest)
- (void)uitest_nothing {}
@end

static void Samples(void) {
    NSString *home = @(getenv("AME_HOME"));
    NSDictionary *profiles = @{@"selectedProfile": @"Fabric with shaders and many mods", @"profiles": @{
        @"Fabric with shaders and many mods": @{@"name": @"Fabric with shaders and many mods", @"lastVersionId": @"fabric-loader-0.18.1-1.21.11"}.mutableCopy,
        @"Survival": @{@"name": @"Survival", @"lastVersionId": @"26.3"}.mutableCopy,
        @"(Default)": @{@"name": @"(Default)", @"lastVersionId": @"latest-release"}.mutableCopy,
    }};
    [[NSJSONSerialization dataWithJSONObject:profiles options:0 error:nil] writeToFile:[@(getenv("GAME_DIR")) stringByAppendingPathComponent:@"launcher_profiles.json"] atomically:YES];
    [[NSJSONSerialization dataWithJSONObject:@{@"username": @"CrystalPlayer_16", @"profileId": @"00000000-0000-0000-0000-000000000000", @"accessToken": @"0"} options:0 error:nil]
        writeToFile:[home stringByAppendingPathComponent:@"accounts/CrystalPlayer_16.json"] atomically:YES];
    setPrefObject(@"internal.selected_account", @"CrystalPlayer_16");
    // The falling snow keeps a Mac without a graphics chip busy for longer than the test waits
    setPrefObject(@"general.christmas", @NO);
    for (NSString *folder in @[@"mods", @"screenshots", @"saves/My first world", @"resourcepacks"]) [NSFileManager.defaultManager createDirectoryAtPath:[@(getenv("GAME_DIR")) stringByAppendingPathComponent:folder] withIntermediateDirectories:YES attributes:nil error:nil];
    [@"x" writeToFile:[@(getenv("GAME_DIR")) stringByAppendingPathComponent:@"mods/a-mod-with-a-really-long-file-name-fabric-1.21.11-2.4.1.jar"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

int main(int argc, char *argv[]) {
    out = @(getenv("UITEST_OUT"));
    // simctl loses what goes to its own files
    freopen([out stringByAppendingPathComponent:@"log"].fileSystemRepresentation, "a", stderr);
    setlinebuf(stderr);
    setenv("BUNDLE_PATH", NSBundle.mainBundle.bundlePath.UTF8String, 1);
    init_setupHomeDirectory();
    loadPreferences(NO);
    init_hookUIKitConstructor();
    init_setupMultiDir();
    init_setupAccounts();
    init_setupCustomControls();
    Samples();
    toggleIsolatedPref(NO);
    [PLProfiles updateCurrent];
    method_exchangeImplementations(class_getInstanceMethod(SurfaceViewController.class, NSSelectorFromString(@"launchMinecraft")), class_getInstanceMethod(SurfaceViewController.class, @selector(uitest_nothing)));
    [NSThread detachNewThreadWithBlock:^{
        while (!UIWindow.mainWindow) usleep(100000);
        sleep(3);
        Visit(YES);
        Turn(UIInterfaceOrientationMaskLandscapeRight);
        Visit(YES);
        [@"" writeToFile:[out stringByAppendingPathComponent:@"done"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }];
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
