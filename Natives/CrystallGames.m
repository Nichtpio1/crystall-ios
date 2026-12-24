#import "CrystallBackdrop.h"
#import "CrystallGames.h"
#import "CrystallWatch.h"
#import "CrystallBuiltInJIT.h"
#import "CrystallSteamFiles.h"
#import "LauncherPreferences.h"
#import "utils.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <unistd.h>
#import <objc/message.h>
#import <objc/runtime.h>

// See CrystallGames.h. The engine's code asks Bundle.main for its version (CFBundleVersion), and its games'
// recommended settings switch fixes on by that number in BCD's numbering ("from build 598 on"). Inside
// Crystall, Bundle.main is Crystall, whose build number is Crystall's own beta number. So for calls that
// come from the engine's code (and only those), the main bundle answers with the engine's version, kept in
// Crystall.app/CrystallGamesEngine.plist (the engine's own Info.plist).

static NSString *const CGEngineFile = @"CrystallGamesEngine.dylib";
static NSString *const CGEnginePlist = @"CrystallGamesEngine.plist";

static void *engineHandle;
// Crystall NX, the Switch versions (see CrystallGames.h)
static NSString *const CGNXFile = @"CrystallNXEngine.dylib";
static void *nxHandle;
static NSDictionary *engineInfo;
static IMP originalObjectForKey, originalInfoDictionary;

static BOOL CGCallerIsEngine(void *returnAddress) {
    Dl_info info;
    if (returnAddress && dladdr(returnAddress, &info) && info.dli_fname) {
        return strstr(info.dli_fname, "/CrystallGamesEngine.dylib") != NULL;
    }
    return NO;
}

static BOOL CGVersionKey(id key) {
    return [key isEqual:@"CFBundleVersion"] || [key isEqual:@"CFBundleShortVersionString"];
}

static id CGObjectForInfoDictionaryKey(NSBundle *self, SEL _cmd, NSString *key) {
    if (engineInfo && CGVersionKey(key) && self == NSBundle.mainBundle &&
        CGCallerIsEngine(__builtin_return_address(0)) && engineInfo[key]) {
        return engineInfo[key];
    }
    return ((id (*)(id, SEL, id))originalObjectForKey)(self, _cmd, key);
}

static NSDictionary *CGInfoDictionary(NSBundle *self, SEL _cmd) {
    NSDictionary *info = ((id (*)(id, SEL))originalInfoDictionary)(self, _cmd);
    if (engineInfo && self == NSBundle.mainBundle && CGCallerIsEngine(__builtin_return_address(0))) {
        static NSDictionary *merged;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSMutableDictionary *copy = info.mutableCopy ?: [NSMutableDictionary new];
            for (NSString *key in @[@"CFBundleVersion", @"CFBundleShortVersionString"]) {
                if (engineInfo[key]) copy[key] = engineInfo[key];
            }
            merged = copy;
        });
        return merged;
    }
    return info;
}

#pragma mark - Sound

// The engines ask for sound of their own ("playback"). iOS then stops the sound of other apps, and the other way round:
// music or a video started while the game loads silenced the game for the rest of the session. As for Java, only the
// setting "Pause audio when game opens" keeps it like that; without it both are heard and neither stops the other.
static AVAudioSessionCategoryOptions CGSoundOptions(AVAudioSessionCategory category, AVAudioSessionCategoryOptions options) {
    BOOL both = [category isEqualToString:AVAudioSessionCategoryPlayback] && !getPrefBool(@"video.silence_other_audio");
    return both ? options | AVAudioSessionCategoryOptionMixWithOthers : options;
}

static IMP originalSetCategory, originalSetCategoryOptions, originalSetCategoryMode;

static BOOL CGSetCategory(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory category, NSError **error) {
    AVAudioSessionCategoryOptions options = CGSoundOptions(category, 0);
    if (options) {
        return ((BOOL (*)(id, SEL, id, NSUInteger, NSError **))originalSetCategoryOptions)
            (self, @selector(setCategory:withOptions:error:), category, options, error);
    }
    return ((BOOL (*)(id, SEL, id, NSError **))originalSetCategory)(self, _cmd, category, error);
}

static BOOL CGSetCategoryOptions(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory category,
                                 AVAudioSessionCategoryOptions options, NSError **error) {
    return ((BOOL (*)(id, SEL, id, NSUInteger, NSError **))originalSetCategoryOptions)
        (self, _cmd, category, CGSoundOptions(category, options), error);
}

static BOOL CGSetCategoryMode(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory category, AVAudioSessionMode mode,
                              AVAudioSessionCategoryOptions options, NSError **error) {
    return ((BOOL (*)(id, SEL, id, id, NSUInteger, NSError **))originalSetCategoryMode)
        (self, _cmd, category, mode, CGSoundOptions(category, options), error);
}

static void CGPrepareSound(void) {
    // The engine starts its sound again after a call, an alarm or an app switch. Off in the engine unless asked for
    setenv("MADEIRA_AUDIO_RESUME", "1", 1);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class session = AVAudioSession.class;
        Method simple = class_getInstanceMethod(session, @selector(setCategory:error:));
        Method options = class_getInstanceMethod(session, @selector(setCategory:withOptions:error:));
        Method mode = class_getInstanceMethod(session, @selector(setCategory:mode:options:error:));
        // The originals first: the new functions use them at once
        originalSetCategory = method_getImplementation(simple);
        originalSetCategoryOptions = method_getImplementation(options);
        originalSetCategoryMode = method_getImplementation(mode);
        method_setImplementation(simple, (IMP)CGSetCategory);
        method_setImplementation(options, (IMP)CGSetCategoryOptions);
        method_setImplementation(mode, (IMP)CGSetCategoryMode);
    });
}

static void CGInstallVersionAnswer(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:CGEnginePlist];
        engineInfo = [NSDictionary dictionaryWithContentsOfFile:path];
        if (!engineInfo) {
            NSLog(@"[Games] %@ is missing: the engine sees Crystall's version", CGEnginePlist);
            return;
        }
        Method objectForKey = class_getInstanceMethod(NSBundle.class, @selector(objectForInfoDictionaryKey:));
        Method infoDictionary = class_getInstanceMethod(NSBundle.class, @selector(infoDictionary));
        originalObjectForKey = method_setImplementation(objectForKey, (IMP)CGObjectForInfoDictionaryKey);
        originalInfoDictionary = method_setImplementation(infoDictionary, (IMP)CGInfoDictionary);
    });
}

#pragma mark - The screen the engine is shown in

// Holds the engine's screens and puts a small button back to the launcher over them
API_AVAILABLE(ios(15.0))
@interface CrystallGamesContainer : UIViewController
@property(nonatomic) UIViewController *engine;
// The engine's screen has its own way back (CrystallGamesEntry.hasOwnBackButton): no button of Crystall's over it
@property(nonatomic) BOOL engineHasBackButton;
@property(nonatomic) NSTimer *controlsTimer;
@end

// The engine draws its starting screen, the menu button and the touch controls in one window above the game. It makes that
// window once and gives it the scene's size only then and when the iPad turns: after Crystall's window changed its size, or
// its scene was closed and opened again, a game could run without any button. nil until the engine made it.
static UIWindow *CGControlsWindow(void) {
    static __weak UIWindow *known; // the engine keeps it; a closed scene no longer lists it
    if (known) return known;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if ([NSStringFromClass(window.class) hasSuffix:@".ControlsWindow"]) known = window;
        }
    }
    return known;
}

static void CGKeepControlsVisible(UIWindowScene *scene) {
    UIWindow *controls = scene ? CGControlsWindow() : nil;
    if (!controls) return;
    CGRect bounds = scene.coordinateSpace.bounds;
    BOOL moved = controls.windowScene != scene, resized = !CGRectEqualToRect(controls.frame, bounds);
    if (!moved && !resized && !controls.hidden && controls.alpha > 0) return;
    NSLog(@"[Games] Buttons back: other scene %d, frame %@ in %@, hidden %d", moved, NSStringFromCGRect(controls.frame),
          NSStringFromCGRect(bounds), controls.hidden);
    if (moved) controls.windowScene = scene;
    controls.frame = bounds;
    controls.alpha = 1;
    controls.hidden = NO; // never the key window: the game keeps the keyboard
}

@implementation CrystallGamesContainer

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.controlsTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.controlsTimer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        CrystallGamesContainer *container = weakSelf;
        if (!container) [timer invalidate];
        else CGKeepControlsVisible(container.view.window.windowScene);
    }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.controlsTimer invalidate];
    self.controlsTimer = nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    [self addChildViewController:self.engine];
    self.engine.view.frame = self.view.bounds;
    self.engine.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.engine.view];
    [self.engine didMoveToParentViewController:self];
    if (self.engineHasBackButton) return;

    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = localize(@"crystall.games.back", nil);
    config.image = [UIImage systemImageNamed:@"chevron.backward"];
    config.imagePadding = 4;
    config.buttonSize = UIButtonConfigurationSizeSmall;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseBackgroundColor = [UIColor colorWithRed:0x8b/255.0 green:0x46/255.0 blue:0xc8/255.0 alpha:0.85];
    config.baseForegroundColor = UIColor.whiteColor;
    UIButton *back = [UIButton buttonWithConfiguration:config primaryAction:
        [UIAction actionWithHandler:^(UIAction *action) {
            [self dismissViewControllerAnimated:YES completion:nil];
        }]];
    back.translatesAutoresizingMaskIntoConstraints = NO;
    back.accessibilityLabel = localize(@"crystall.games.back", nil);
    [self.view addSubview:back];
    [NSLayoutConstraint activateConstraints:@[
        [back.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:12],
        [back.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
    ]];
}

- (UIViewController *)childViewControllerForStatusBarHidden { return self.engine; }
- (UIViewController *)childViewControllerForHomeIndicatorAutoHidden { return self.engine; }
- (UIViewController *)childViewControllerForScreenEdgesDeferringSystemGestures { return self.engine; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return self.engine.supportedInterfaceOrientations; }

@end

#pragma mark - Pictures and text from the game's Steam store page

// The pictures belong to the games' publisher, so Crystall doesn't ship them: like a launcher, it shows the
// ones on the game's Steam store page, loaded from Steam's servers and kept in Caches/CrystallGames.

static NSString *CGCachePath(NSString *url) {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
        stringByAppendingPathComponent:@"CrystallGames"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    // A file name from the address: ASCII letters and digits, the rest "_"
    NSString *address = [url stringByReplacingOccurrencesOfString:@"https://" withString:@""];
    NSMutableString *name = [NSMutableString stringWithCapacity:address.length];
    for (NSUInteger i = 0; i < address.length; i++) {
        unichar c = [address characterAtIndex:i];
        BOOL keep = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.';
        [name appendFormat:@"%C", keep ? c : (unichar)'_'];
    }
    NSString *file = name.length > 200 ? [name substringFromIndex:name.length - 200] : name;
    return [dir stringByAppendingPathComponent:file];
}

// The saved copy when it is younger than maxAge, else the download (saved); offline the older copy or nil.
// done runs on any thread.
static void CGFetch(NSString *url, NSTimeInterval maxAge, void (^done)(NSData *data)) {
    NSURL *address = url.length ? [NSURL URLWithString:url] : nil;
    if (!address) {
        done(nil);
        return;
    }
    NSString *path = CGCachePath(url);
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    NSData *saved = attributes ? [NSData dataWithContentsOfFile:path] : nil;
    if (saved.length && -attributes.fileModificationDate.timeIntervalSinceNow < maxAge) {
        done(saved);
        return;
    }
    NSURLRequest *request = [NSURLRequest requestWithURL:address cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:20];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (data.length && status == 200) {
            [data writeToFile:path atomically:YES];
            done(data);
        } else {
            done(saved.length ? saved : nil);
        }
    }] resume];
}

// A picture (done on the main thread; nil when there is none)
static void CGLoadImage(NSString *url, void (^done)(UIImage *image)) {
    static NSCache<NSString *, UIImage *> *loaded;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ loaded = [NSCache new]; });
    UIImage *known = url.length ? [loaded objectForKey:url] : nil;
    if (known || !url.length) {
        done(known);
        return;
    }
    CGFetch(url, 30 * 24 * 3600, ^(NSData *data) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        // Decoded here, not on the main thread while scrolling
        if (@available(iOS 15.0, *)) image = image.imageByPreparingForDisplay ?: image;
        if (image) [loaded setObject:image forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
    });
}

// The game's store data (Steam's appdetails: description, screenshots, header picture) in the iPad's language;
// done on the main thread, nil when there is none
static void CGLoadStore(NSString *appID, void (^done)(NSDictionary *store)) {
    NSString *language = [NSLocale.preferredLanguages.firstObject hasPrefix:@"de"] ? @"german" : @"english";
    NSString *url = [NSString stringWithFormat:@"https://store.steampowered.com/api/appdetails?appids=%@&l=%@", appID, language];
    CGFetch(url, 3 * 24 * 3600, ^(NSData *data) {
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id entry = [json isKindOfClass:NSDictionary.class] ? json[appID] : nil;
        NSDictionary *store = nil;
        if ([entry isKindOfClass:NSDictionary.class] && [entry[@"success"] boolValue] && [entry[@"data"] isKindOfClass:NSDictionary.class]) {
            store = entry[@"data"];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(store); });
    });
}

static NSString *CGStoreString(NSDictionary *store, NSString *key) {
    id value = store[key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// Steam's descriptions are plain text with HTML's character names in them
static NSString *CGPlainText(NSString *text) {
    if (!text) return nil;
    NSArray<NSArray<NSString *> *> *names = @[@[@"&quot;", @"\""], @[@"&#39;", @"'"], @[@"&apos;", @"'"], @[@"&lt;", @"<"],
                                               @[@"&gt;", @">"], @[@"&nbsp;", @" "], @[@"&amp;", @"&"]];
    for (NSArray<NSString *> *pair in names) {
        text = [text stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    }
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// The screenshots as @[@{thumb, full}]
static NSArray<NSDictionary *> *CGScreenshots(NSDictionary *store) {
    NSMutableArray *shots = [NSMutableArray new];
    id list = store[@"screenshots"];
    if (![list isKindOfClass:NSArray.class]) return shots;
    for (id shot in list) {
        if (![shot isKindOfClass:NSDictionary.class]) continue;
        NSString *thumb = CGStoreString(shot, @"path_thumbnail"), *full = CGStoreString(shot, @"path_full");
        if (thumb.length && full.length) [shots addObject:@{@"thumb": thumb, @"full": full}];
    }
    return shots;
}

static NSString *CGSteamArt(NSString *appID, NSString *file) {
    return [NSString stringWithFormat:@"https://cdn.cloudflare.steamstatic.com/steam/apps/%@/%@", appID, file];
}

#pragma mark - A game's page in the sidebar

static UIColor *CGAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0xc9/255.0 green:0x9a/255.0 blue:0xf2/255.0 alpha:1]
            : [UIColor colorWithRed:0x7d/255.0 green:0x35/255.0 blue:0xbd/255.0 alpha:1];
    }];
}

static UIColor *CGAccentFill(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0x8b/255.0 green:0x46/255.0 blue:0xc8/255.0 alpha:1]
            : [UIColor colorWithRed:0x7d/255.0 green:0x35/255.0 blue:0xbd/255.0 alpha:1];
    }];
}

// The banner: the game's picture, darker towards the bottom, with its logo (or its name) on it
API_AVAILABLE(ios(15.0))
@interface CrystallGameBanner : UIView
@property(nonatomic) UIImageView *picture, *logo;
@property(nonatomic) UILabel *name;
@property(nonatomic) CAGradientLayer *shade;
@property(nonatomic) NSLayoutConstraint *logoAspect;
@end

@implementation CrystallGameBanner

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol {
    self = [super initWithFrame:CGRectZero];
    self.backgroundColor = CGAccentFill();
    self.layer.cornerRadius = 22;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityTraits = UIAccessibilityTraitImage;

    // Until the picture is there: the game's symbol, faint, on Crystall's purple
    UIImageView *placeholder = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:96 weight:UIImageSymbolWeightBold]]];
    placeholder.tintColor = [UIColor colorWithWhite:1 alpha:0.2];
    placeholder.contentMode = UIViewContentModeCenter;

    self.picture = [UIImageView new];
    self.picture.contentMode = UIViewContentModeScaleAspectFill;
    self.picture.clipsToBounds = YES;
    self.picture.alpha = 0;

    self.logo = [UIImageView new];
    self.logo.contentMode = UIViewContentModeScaleAspectFit;
    self.logo.alpha = 0;
    self.logo.layer.shadowColor = UIColor.blackColor.CGColor;
    self.logo.layer.shadowOpacity = 0.5;
    self.logo.layer.shadowRadius = 8;
    self.logo.layer.shadowOffset = CGSizeZero;

    self.name = [UILabel new];
    self.name.text = title;
    self.name.textColor = UIColor.whiteColor;
    self.name.font = [UIFont systemFontOfSize:32 weight:UIFontWeightHeavy];
    self.name.adjustsFontSizeToFitWidth = YES;
    self.name.minimumScaleFactor = 0.6;
    self.name.layer.shadowColor = UIColor.blackColor.CGColor;
    self.name.layer.shadowOpacity = 0.6;
    self.name.layer.shadowRadius = 6;
    self.name.layer.shadowOffset = CGSizeZero;

    for (UIView *view in @[placeholder, self.picture]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:view];
        [NSLayoutConstraint activateConstraints:@[
            [view.topAnchor constraintEqualToAnchor:self.topAnchor],
            [view.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [view.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [view.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        ]];
    }
    self.shade = [CAGradientLayer layer];
    self.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.6].CGColor];
    self.shade.locations = @[@0.4, @1];
    [self.layer addSublayer:self.shade];

    for (UIView *view in @[self.logo, self.name]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:view];
    }
    NSLayoutConstraint *logoHeight = [self.logo.heightAnchor constraintEqualToConstant:92];
    logoHeight.priority = UILayoutPriorityDefaultHigh;
    self.logoAspect = [self.logo.widthAnchor constraintEqualToAnchor:self.logo.heightAnchor multiplier:3];
    NSLayoutConstraint *height = [self.heightAnchor constraintEqualToAnchor:self.widthAnchor multiplier:0.36];
    height.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        height,
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:170],
        [self.heightAnchor constraintLessThanOrEqualToConstant:300],
        [self.logo.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:22],
        [self.logo.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-18],
        [self.logo.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor multiplier:0.6],
        [self.logo.heightAnchor constraintLessThanOrEqualToConstant:92],
        logoHeight, self.logoAspect,
        [self.name.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:22],
        [self.name.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-22],
        [self.name.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-16],
    ]];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.frame = self.bounds;
    [CATransaction commit];
}

- (void)showPicture:(UIImage *)image {
    if (!image) return;
    self.picture.image = image;
    [UIView animateWithDuration:0.3 animations:^{ self.picture.alpha = 1; }];
}

- (void)showLogo:(UIImage *)image {
    if (!image || image.size.height < 1) return;
    self.logoAspect.active = NO;
    self.logoAspect = [self.logo.widthAnchor constraintEqualToAnchor:self.logo.heightAnchor
                                                         multiplier:image.size.width / image.size.height];
    self.logoAspect.active = YES;
    self.logo.image = image;
    [UIView animateWithDuration:0.3 animations:^{
        self.logo.alpha = 1;
        self.name.alpha = 0;
    }];
}

@end

// A screenshot over everything; a tap closes it
API_AVAILABLE(ios(15.0))
@interface CrystallScreenshotViewer : UIViewController
@property(nonatomic) NSString *url;
@property(nonatomic) UIImage *preview;
@end

@implementation CrystallScreenshotViewer

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.92];
    UIImageView *image = [[UIImageView alloc] initWithImage:self.preview];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:image];
    [NSLayoutConstraint activateConstraints:@[
        [image.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [image.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [image.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [image.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
    ]];
    CGLoadImage(self.url, ^(UIImage *full) {
        if (full) image.image = full;
    });
    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    self.view.accessibilityViewIsModal = YES;
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (BOOL)accessibilityPerformEscape {
    [self close];
    return YES;
}

@end

// What the pages of the games look like
@interface CrystallPlainPage : UIViewController
- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style weight:(UIFontWeight)weight color:(UIColor *)color;
- (UIView *)card:(NSArray<UIView *> *)views;
- (UIView *)stepRow:(NSString *)symbol text:(NSString *)text;
- (UIStackView *)show:(NSArray<UIView *> *)views;
@end

@implementation CrystallPlainPage

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *label = [UILabel new];
    UIFontDescriptor *descriptor = [UIFontDescriptor preferredFontDescriptorWithTextStyle:style];
    label.font = [UIFont systemFontOfSize:descriptor.pointSize weight:weight];
    label.adjustsFontForContentSizeCategory = YES;
    label.text = text;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

- (UIView *)card:(NSArray<UIView *> *)views {
    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-16],
    ]];
    return card;
}

- (UIView *)stepRow:(NSString *)symbol text:(NSString *)text {
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.tintColor = CGAccent();
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:24].active = YES;
    UILabel *label = [self label:text style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
    row.spacing = 12;
    row.alignment = UIStackViewAlignmentFirstBaseline;
    return row;
}

// The views below each other, scrolling, over the Home background if there is one
- (UIStackView *)show:(NSArray<UIView *> *)views {
    self.view.backgroundColor = CrystallBackdrop.isShown ? UIColor.clearColor : UIColor.systemGroupedBackgroundColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *page = [[UIStackView alloc] initWithArrangedSubviews:views];
    page.axis = UILayoutConstraintAxisVertical;
    page.spacing = 16;
    page.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:page];

    UILayoutGuide *content = scroll.contentLayoutGuide, *frame = scroll.frameLayoutGuide;
    NSLayoutConstraint *maxWidth = [page.widthAnchor constraintLessThanOrEqualToConstant:760];
    NSLayoutConstraint *fill = [page.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-40];
    fill.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        // Beside the sidebar, which lies over the page's view on iPadOS 26
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [page.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [page.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [page.centerXAnchor constraintEqualToAnchor:frame.centerXAnchor],
        [page.widthAnchor constraintLessThanOrEqualToAnchor:frame.widthAnchor constant:-40],
        maxWidth, fill,
    ]];
    return page;
}

@end

API_AVAILABLE(ios(15.0))
@interface CrystallGamePage : CrystallPlainPage
@property(nonatomic) NSDictionary *game;
@property(nonatomic) CrystallGameBanner *banner;
@property(nonatomic) UILabel *about;
@property(nonatomic) UIView *shotsSection;
@property(nonatomic) UIStackView *shotsRow;
@property(nonatomic) UILabel *source;
@property(nonatomic) NSArray<NSDictionary *> *shots;
// PC (Steam or Microsoft, the games engine), Switch (Crystall NX) or streamed from the PC: what Play opens
@property(nonatomic) UISegmentedControl *version;
@property(nonatomic) UILabel *kind;
@property(nonatomic) UIButton *steamButton;
@property(nonatomic) UIView *howPC, *howSwitch, *howStream, *statePC, *stateSwitch, *stateStream;
@end

@implementation CrystallGamePage

- (NSString *)versionKey { return [@"crystall.version." stringByAppendingString:self.game[@"id"]]; }
- (BOOL)switchChosen { return self.version.selectedSegmentIndex == 1; }
- (BOOL)streamChosen { return self.version.selectedSegmentIndex == 2; }

- (void)showVersion {
    BOOL sw = self.switchChosen, stream = self.streamChosen;
    self.kind.text = localize(sw ? @"crystall.switch.kind" : stream ? @"crystall.stream.kind" : @"crystall.games.kind", nil);
    self.steamButton.hidden = sw;
    self.howPC.hidden = self.statePC.hidden = sw || stream;
    self.howSwitch.hidden = self.stateSwitch.hidden = !sw;
    self.howStream.hidden = self.stateStream.hidden = !stream;
}

- (NSString *)imageName { return self.game[@"symbol"]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.game[@"title"];
    NSString *title = self.game[@"title"];
    self.banner = [[CrystallGameBanner alloc] initWithTitle:title symbol:self.game[@"symbol"]];
    UILabel *kind = [self label:localize(@"crystall.games.kind", nil) style:UIFontTextStyleSubheadline
                         weight:UIFontWeightMedium color:UIColor.secondaryLabelColor];
    self.kind = kind;

    // Which version Play opens: the PC game (Steam or Microsoft), your own Switch copy or the game on your PC
    self.version = [[UISegmentedControl alloc] initWithItems:@[
        localize(@"crystall.switch.picker.pc", nil), localize(@"crystall.switch.picker.switch", nil), localize(@"crystall.stream.picker", nil)]];
    self.version.apportionsSegmentWidthsByContent = YES;
    self.version.selectedSegmentIndex = MAX(0, MIN(2, [NSUserDefaults.standardUserDefaults integerForKey:self.versionKey]));
    self.version.selectedSegmentTintColor = CGAccentFill();
    [self.version setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateSelected];
    [self.version.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;

    // Play
    UIButtonConfiguration *playConfig = [UIButtonConfiguration filledButtonConfiguration];
    playConfig.title = localize(@"crystall.games.play", nil);
    playConfig.image = [UIImage systemImageNamed:@"play.fill"];
    playConfig.imagePadding = 8;
    playConfig.buttonSize = UIButtonConfigurationSizeLarge;
    playConfig.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    playConfig.baseBackgroundColor = CGAccentFill();
    playConfig.baseForegroundColor = UIColor.whiteColor;
    __weak CrystallGamePage *weakSelf = self;
    UIButton *play = [UIButton buttonWithConfiguration:playConfig primaryAction:
        [UIAction actionWithHandler:^(UIAction *action) {
            if (weakSelf.switchChosen) {
                [CrystallGames openSwitchGame:weakSelf.game[@"id"] from:weakSelf];
            } else if (weakSelf.streamChosen) {
                [CrystallGames openStream:weakSelf.game[@"id"] from:weakSelf];
            } else {
                [CrystallGames openGame:weakSelf.game[@"id"] from:weakSelf];
            }
        }]];
    [self.version addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [NSUserDefaults.standardUserDefaults setInteger:weakSelf.version.selectedSegmentIndex forKey:weakSelf.versionKey];
        [UIView animateWithDuration:0.2 animations:^{ [weakSelf showVersion]; }];
    }] forControlEvents:UIControlEventValueChanged];
    [play.heightAnchor constraintGreaterThanOrEqualToConstant:54].active = YES;
    [play setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    // Steam store page
    UIButtonConfiguration *steamConfig = [UIButtonConfiguration tintedButtonConfiguration];
    steamConfig.title = localize(@"crystall.games.steam", nil);
    steamConfig.image = [UIImage systemImageNamed:@"cart"];
    steamConfig.imagePadding = 8;
    steamConfig.buttonSize = UIButtonConfigurationSizeLarge;
    steamConfig.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    steamConfig.baseForegroundColor = CGAccent();
    steamConfig.baseBackgroundColor = CGAccent();
    UIButton *steam = [UIButton buttonWithConfiguration:steamConfig primaryAction:
        [UIAction actionWithHandler:^(UIAction *action) {
            NSString *appID = weakSelf.game[@"steam"];
            openLink(weakSelf, [NSURL URLWithString:[NSString stringWithFormat:@"https://store.steampowered.com/app/%@/", appID]]);
        }]];
    self.steamButton = steam;
    [steam setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [steam setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[play, steam]];
    buttons.spacing = 12;
    buttons.alignment = UIStackViewAlignmentFill;

    // From the store page, once it is loaded (hidden until then)
    self.about = [self label:nil style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor];
    self.about.hidden = YES;
    UIScrollView *shotsScroll = [UIScrollView new];
    shotsScroll.showsHorizontalScrollIndicator = NO;
    shotsScroll.clipsToBounds = NO;
    self.shotsRow = [UIStackView new];
    self.shotsRow.spacing = 12;
    self.shotsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [shotsScroll addSubview:self.shotsRow];
    [NSLayoutConstraint activateConstraints:@[
        [self.shotsRow.topAnchor constraintEqualToAnchor:shotsScroll.contentLayoutGuide.topAnchor],
        [self.shotsRow.bottomAnchor constraintEqualToAnchor:shotsScroll.contentLayoutGuide.bottomAnchor],
        [self.shotsRow.leadingAnchor constraintEqualToAnchor:shotsScroll.contentLayoutGuide.leadingAnchor],
        [self.shotsRow.trailingAnchor constraintEqualToAnchor:shotsScroll.contentLayoutGuide.trailingAnchor],
        [self.shotsRow.heightAnchor constraintEqualToAnchor:shotsScroll.frameLayoutGuide.heightAnchor],
        [shotsScroll.heightAnchor constraintEqualToConstant:140],
    ]];
    UIStackView *shotsSection = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self label:localize(@"crystall.games.shots", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        shotsScroll]];
    shotsSection.axis = UILayoutConstraintAxisVertical;
    shotsSection.spacing = 10;
    shotsSection.hidden = YES;
    self.shotsSection = shotsSection;

    UIView *howSwitch = [self card:@[
        [self label:localize(@"crystall.games.how", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"key.fill" text:localize(@"crystall.switch.step.files", nil)],
        [self stepRow:@"bolt.fill" text:localize(@"crystall.games.step.jit", nil)],
        [self stepRow:@"play.circle" text:[NSString stringWithFormat:localize(@"crystall.switch.step.play", nil), title]],
    ]];
    NSString *nx = CrystallGames.switchVersion;
    UIView *stateSwitch = [self card:@[
        [self label:localize(@"crystall.games.state", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self label:localize(@"crystall.switch.note", nil) style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor],
        [self label:nx ? [NSString stringWithFormat:localize(@"crystall.switch.engine", nil), nx] : localize(@"crystall.switch.missing", nil)
              style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor],
    ]];

    UIView *how = [self card:@[
        [self label:localize(@"crystall.games.how", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"cart" text:[NSString stringWithFormat:localize(@"crystall.games.step.steam", nil), title]],
        [self stepRow:@"bolt.fill" text:localize(@"crystall.games.step.jit", nil)],
        [self stepRow:@"play.circle" text:[NSString stringWithFormat:localize(@"crystall.games.step.play", nil), title]],
    ]];

    UIView *howStream = [self card:@[
        [self label:localize(@"crystall.games.how", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"desktopcomputer" text:[NSString stringWithFormat:localize(@"crystall.stream.step.pc", nil), title]],
        [self stepRow:@"wifi" text:localize(@"crystall.stream.step.network", nil)],
        [self stepRow:@"play.circle" text:localize(@"crystall.stream.step.play", nil)],
    ]];
    UIView *stateStream = [self card:@[
        [self label:localize(@"crystall.games.state", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self label:localize(@"crystall.stream.note", nil) style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor],
        [self label:localize(@"crystall.stream.library", nil) style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor],
    ]];

    NSString *engine = CrystallGames.engineVersion;
    NSString *status = engine
        ? [NSString stringWithFormat:localize(@"crystall.games.engine", nil), engine]
        : localize(@"crystall.games.engine.missing", nil);
    UIView *state = [self card:@[
        [self label:localize(@"crystall.games.state", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self label:localize(self.game[@"note"], nil) style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor],
        [self label:status style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor],
    ]];

    self.source = [self label:localize(@"crystall.games.source", nil) style:UIFontTextStyleCaption1
                       weight:UIFontWeightRegular color:UIColor.tertiaryLabelColor];
    self.source.hidden = YES;

    self.howPC = how;
    self.statePC = state;
    self.howSwitch = howSwitch;
    self.stateSwitch = stateSwitch;
    self.howStream = howStream;
    self.stateStream = stateStream;
    [self showVersion];

    UIStackView *page = [self show:@[self.banner, kind, self.version, buttons, self.about, shotsSection,
        how, howSwitch, howStream, state, stateSwitch, stateStream, self.source]];
    [page setCustomSpacing:10 afterView:self.banner];
    [page setCustomSpacing:20 afterView:buttons];
    [page setCustomSpacing:24 afterView:shotsSection];

    [self loadStorePage];
}

// The banner, the logo, the description and the screenshots from the game's Steam store page
- (void)loadStorePage {
    NSString *appID = self.game[@"steam"];
    if (!appID.length) return;
    __weak CrystallGamePage *weakSelf = self;
    CGLoadImage(CGSteamArt(appID, @"logo.png"), ^(UIImage *image) {
        [weakSelf.banner showLogo:image];
    });
    CGLoadStore(appID, ^(NSDictionary *store) {
        CrystallGamePage *page = weakSelf;
        if (!page) return;
        NSArray<NSDictionary *> *shots = CGScreenshots(store);
        // The library banner; newer games have it only under an address the store data doesn't give, so their
        // first screenshot stands in
        CGLoadImage(CGSteamArt(appID, @"library_hero.jpg"), ^(UIImage *hero) {
            if (hero) {
                [weakSelf.banner showPicture:hero];
            } else {
                CGLoadImage(shots.firstObject[@"full"] ?: CGStoreString(store, @"header_image"), ^(UIImage *picture) {
                    [weakSelf.banner showPicture:picture];
                });
            }
        });
        if (!store) return;
        NSString *about = CGPlainText(CGStoreString(store, @"short_description"));
        if (about.length) {
            page.about.text = about;
            page.about.hidden = NO;
        }
        [page showScreenshots:shots];
        page.source.hidden = NO;
    });
}

- (void)showScreenshots:(NSArray<NSDictionary *> *)shots {
    self.shots = shots;
    for (UIView *view in self.shotsRow.arrangedSubviews) [view removeFromSuperview];
    NSInteger index = 0;
    for (NSDictionary *shot in shots) {
        UIImageView *thumb = [UIImageView new];
        thumb.backgroundColor = UIColor.tertiarySystemFillColor;
        thumb.contentMode = UIViewContentModeScaleAspectFill;
        thumb.clipsToBounds = YES;
        thumb.layer.cornerRadius = 12;
        thumb.layer.cornerCurve = kCACornerCurveContinuous;
        thumb.tag = index++;
        thumb.userInteractionEnabled = YES;
        thumb.isAccessibilityElement = YES;
        thumb.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitImage;
        thumb.accessibilityLabel = [NSString stringWithFormat:@"%@ %ld", localize(@"crystall.games.shots", nil), (long)index];
        [thumb addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openScreenshot:)]];
        [thumb.widthAnchor constraintEqualToAnchor:thumb.heightAnchor multiplier:16.0 / 9.0].active = YES;
        [self.shotsRow addArrangedSubview:thumb];
        CGLoadImage(shot[@"thumb"], ^(UIImage *image) {
            thumb.image = image;
        });
    }
    self.shotsSection.hidden = shots.count == 0;
}

- (void)openScreenshot:(UITapGestureRecognizer *)tap {
    NSInteger index = tap.view.tag;
    if (index < 0 || index >= (NSInteger)self.shots.count) return;
    CrystallScreenshotViewer *viewer = [CrystallScreenshotViewer new];
    viewer.url = self.shots[index][@"full"];
    viewer.preview = ((UIImageView *)tap.view).image;
    viewer.modalPresentationStyle = UIModalPresentationOverFullScreen;
    viewer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:viewer animated:YES completion:nil];
}

@end

#pragma mark -

#pragma mark - Every game from the Steam on your PC

API_AVAILABLE(ios(15.0))
@interface CrystallSteamPage : CrystallPlainPage
@property(nonatomic) UISegmentedControl *what;
@end

@implementation CrystallSteamPage

- (NSString *)imageName { return @"play.tv"; }

// One line of the picture settings (read by Natives/steamstream/CrystallStream.m when a stream starts)
- (UIView *)picture:(NSString *)title key:(NSString *)key values:(NSArray<NSNumber *> *)values names:(NSArray<NSString *> *)names usual:(NSInteger)usual {
    UISegmentedControl *choice = [[UISegmentedControl alloc] initWithItems:names];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSUInteger at = [values indexOfObject:@([defaults integerForKey:key])];
    choice.selectedSegmentIndex = at == NSNotFound ? [values indexOfObject:@(usual)] : at;
    choice.selectedSegmentTintColor = CGAccentFill();
    choice.accessibilityLabel = title;
    [choice setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateSelected];
    __weak UISegmentedControl *weakChoice = choice;
    [choice addAction:[UIAction actionWithHandler:^(UIAction *action) {
        NSInteger index = weakChoice.selectedSegmentIndex;
        if (index >= 0 && index < (NSInteger)values.count) [defaults setInteger:values[index].integerValue forKey:key];
    }] forControlEvents:UIControlEventValueChanged];
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self label:title style:UIFontTextStyleSubheadline weight:UIFontWeightMedium color:UIColor.secondaryLabelColor], choice]];
    line.axis = UILayoutConstraintAxisVertical;
    line.spacing = 6;
    return line;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Steam";
    CrystallGameBanner *banner = [[CrystallGameBanner alloc] initWithTitle:@"Steam" symbol:@"play.tv"];
    UILabel *heading = [self label:localize(@"crystall.steam.title", nil) style:UIFontTextStyleTitle2 weight:UIFontWeightBold color:UIColor.labelColor];
    UILabel *kind = [self label:localize(@"crystall.steam.kind", nil) style:UIFontTextStyleSubheadline
                         weight:UIFontWeightMedium color:UIColor.secondaryLabelColor];

    self.what = [[UISegmentedControl alloc] initWithItems:@[localize(@"crystall.steam.library", nil), localize(@"crystall.steam.desktop", nil)]];
    self.what.selectedSegmentIndex = [NSUserDefaults.standardUserDefaults boolForKey:@"crystall.steam.desktop"] ? 1 : 0;
    self.what.selectedSegmentTintColor = CGAccentFill();
    [self.what setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateSelected];
    [self.what.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;
    __weak CrystallSteamPage *weakSelf = self;
    [self.what addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [NSUserDefaults.standardUserDefaults setBool:weakSelf.what.selectedSegmentIndex == 1 forKey:@"crystall.steam.desktop"];
    }] forControlEvents:UIControlEventValueChanged];

    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = localize(@"crystall.steam.play", nil);
    config.image = [UIImage systemImageNamed:@"play.fill"];
    config.imagePadding = 8;
    config.buttonSize = UIButtonConfigurationSizeLarge;
    config.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    config.baseBackgroundColor = CGAccentFill();
    config.baseForegroundColor = UIColor.whiteColor;
    UIButton *play = [UIButton buttonWithConfiguration:config primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        [CrystallGames streamFromPC:weakSelf.what.selectedSegmentIndex == 1 ? @"desktop" : @"library" from:weakSelf];
    }]];
    [play.heightAnchor constraintGreaterThanOrEqualToConstant:54].active = YES;

    UIButtonConfiguration *other = [UIButtonConfiguration grayButtonConfiguration];
    other.title = localize(@"crystall.watch.title", nil);
    other.image = [UIImage systemImageNamed:@"ipad.and.iphone"];
    other.imagePadding = 8;
    other.buttonSize = UIButtonConfigurationSizeLarge;
    other.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    UIButton *device = [UIButton buttonWithConfiguration:other primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [CrystallWatch openFrom:weakSelf]; }]];

    UIView *how = [self card:@[
        [self label:localize(@"crystall.games.how", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"desktopcomputer" text:localize(@"crystall.steam.step.pc", nil)],
        [self stepRow:@"wifi" text:localize(@"crystall.stream.step.network", nil)],
        [self stepRow:@"play.circle" text:localize(@"crystall.steam.step.play", nil)],
    ]];
    UIView *controls = [self card:@[
        [self label:localize(@"crystall.steam.controls", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"gamecontroller" text:localize(@"crystall.steam.controls.pad", nil)],
        [self stepRow:@"keyboard" text:localize(@"crystall.steam.controls.keyboard", nil)],
        [self stepRow:@"hand.tap" text:localize(@"crystall.steam.controls.mouse", nil)],
        [self stepRow:@"slider.horizontal.3" text:localize(@"crystall.steam.controls.move", nil)],
    ]];
    BOOL fast = UIScreen.mainScreen.maximumFramesPerSecond >= 120;
    UIView *picture = [self card:@[
        [self label:localize(@"crystall.steam.picture", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self picture:localize(@"crystall.steam.picture.size", nil) key:@"crystall.stream.height" values:@[@720, @1080, @1440]
                names:@[@"720p", @"1080p", @"1440p"] usual:1080],
        [self picture:localize(@"crystall.steam.picture.rate", nil) key:@"crystall.stream.rate" values:fast ? @[@30, @60, @120] : @[@30, @60]
                names:fast ? @[@"30", @"60", @"120"] : @[@"30", @"60"] usual:60],
        [self picture:localize(@"crystall.steam.picture.data", nil) key:@"crystall.stream.mbit" values:@[@10, @20, @30, @50, @80]
                names:@[@"10", @"20", @"30", @"50", @"80"] usual:30],
        [self picture:localize(@"crystall.steam.startup", nil) key:@"crystall.stream.startup" values:@[@1, @2]
                names:@[localize(@"crystall.steam.startup.on", nil), localize(@"crystall.steam.startup.off", nil)] usual:1],
        [self label:localize(@"crystall.steam.picture.note", nil) style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor],
    ]];
    UIView *state = [self card:@[
        [self label:localize(@"crystall.games.state", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self label:localize(@"crystall.stream.note", nil) style:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.labelColor],
        [self label:localize(@"crystall.stream.library", nil) style:UIFontTextStyleFootnote weight:UIFontWeightRegular color:UIColor.secondaryLabelColor],
    ]];
    UIStackView *page = [self show:@[banner, heading, kind, self.what, play, device, picture, how, controls, state]];
    [page setCustomSpacing:4 afterView:heading];
    [page setCustomSpacing:24 afterView:device];
}

@end

@implementation CrystallGames

+ (NSArray<NSDictionary *> *)games {
    return @[
        @{@"id": @"minecraft-legends", @"title": @"Minecraft Legends", @"steam": @"1928870",
          @"symbol": @"flag.fill", @"note": @"crystall.games.note.legends"},
        @{@"id": @"minecraft-dungeons", @"title": @"Minecraft Dungeons", @"steam": @"1672970",
          @"symbol": @"shield.fill", @"note": @"crystall.games.note.dungeons"},
        @{@"id": @"minecraft-dungeons-2", @"title": @"Minecraft Dungeons II", @"steam": @"1912410",
          @"symbol": @"shield.lefthalf.filled", @"note": @"crystall.games.note.dungeons2"},
    ];
}

+ (UIViewController *)pageForGame:(NSString *)gameID {
    for (NSDictionary *game in self.games) {
        if ([game[@"id"] isEqual:gameID]) {
            if (@available(iOS 15.0, *)) {
                CrystallGamePage *page = [CrystallGamePage new];
                page.game = game;
                page.title = game[@"title"];
                return page;
            }
            return nil;
        }
    }
    return nil;
}

+ (UIViewController *)steamPage {
    if (@available(iOS 15.0, *)) {
        CrystallSteamPage *page = [CrystallSteamPage new];
        page.title = @"Steam";
        return page;
    }
    return nil;
}

+ (NSString *)symbolForGame:(NSString *)gameID {
    for (NSDictionary *game in self.games) {
        if ([game[@"id"] isEqual:gameID]) return game[@"symbol"];
    }
    return @"gamecontroller";
}

// The sidebar's picture: the middle of the game's Steam library cover (or of its store header), rounded
static UIImage *CGSidebarPicture(UIImage *image, CGFloat side) {
    CGFloat crop = MIN(image.size.width, image.size.height);
    if (crop < 1) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:side * 0.24] addClip];
        CGFloat scale = side / crop;
        CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
        [image drawInRect:CGRectMake((side - drawn.width) / 2, (side - drawn.height) / 2, drawn.width, drawn.height)];
    }];
}

+ (UIImage *)sidebarPictureForGame:(NSString *)gameID loaded:(void (^)(void))loaded {
    static NSMutableDictionary<NSString *, UIImage *> *pictures;
    static NSMutableSet<NSString *> *asked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pictures = [NSMutableDictionary new];
        asked = [NSMutableSet new];
    });
    if (pictures[gameID]) return pictures[gameID];
    if ([asked containsObject:gameID]) return nil;
    [asked addObject:gameID];
    NSString *appID = nil;
    for (NSDictionary *game in self.games) {
        if ([game[@"id"] isEqual:gameID]) appID = game[@"steam"];
    }
    if (!appID.length) return nil;
    void (^use)(UIImage *) = ^(UIImage *image) {
        UIImage *picture = image ? CGSidebarPicture(image, 40) : nil;
        if (!picture) return;
        pictures[gameID] = picture;
        if (loaded) loaded();
    };
    CGLoadImage(CGSteamArt(appID, @"library_600x900.jpg"), ^(UIImage *cover) {
        if (cover) {
            use(cover);
            return;
        }
        // Newer games: the store header
        CGLoadStore(appID, ^(NSDictionary *store) {
            CGLoadImage(CGStoreString(store, @"header_image"), use);
        });
    });
    return nil;
}

+ (NSString *)enginePath {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:CGEngineFile];
}

+ (BOOL)engineInstalled {
    return [NSFileManager.defaultManager fileExistsAtPath:self.enginePath];
}

+ (NSString *)engineVersion {
    if (!self.engineInstalled) return nil;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
        [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:CGEnginePlist]];
    return info[@"CFBundleShortVersionString"] ?: @"?";
}

+ (void)tell:(UIViewController *)presenter title:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static BOOL engineScriptAttached;

// A picture drawn with Metal, or a video, that fills much of the screen
static BOOL CGShowsPicture(UIView *view, CGFloat area, int depth) {
    if (view.hidden || view.alpha < 0.01 || depth > 40) return NO;
    BOOL picture = [view.layer isKindOfClass:CAMetalLayer.class] || [view.layer isKindOfClass:AVSampleBufferDisplayLayer.class];
    if (picture && view.bounds.size.width * view.bounds.size.height > area) return YES;
    for (UIView *child in view.subviews) {
        if (CGShowsPicture(child, area, depth + 1)) return YES;
    }
    return NO;
}

+ (BOOL)gameRunningIn:(UIWindowScene *)scene {
    static int (*running)(void);
    static void *asked;
    if (engineHandle && asked != engineHandle) {
        asked = engineHandle;
        running = dlsym(engineHandle, "wine_process_is_running");
    }
    if (running && running()) return YES;
    // Looked at four times a second: the controller code asks at every frame
    static CFTimeInterval next;
    static BOOL shown;
    CFTimeInterval now = CACurrentMediaTime();
    if (now < next) return shown;
    next = now + 0.25;
    shown = NO;
    for (UIWindow *window in scene.windows) {
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) {
            top = top.presentedViewController;
            NSString *name = NSStringFromClass(top.class);
            BOOL game = [name isEqualToString:@"CrystallGamesContainer"] || [name isEqualToString:@"CrystallStreamController"];
            CGFloat area = window.bounds.size.width * window.bounds.size.height * 0.3;
            // The engine puts its picture into the window itself
            if (game && CGShowsPicture(engineHandle && !running ? window : top.view, area, 0)) shown = YES;
        }
    }
    return shown;
}

static __weak UIViewController *openedContainer;
static NSString *openedTitle;

+ (NSString *)openedGame {
    return openedContainer.presentingViewController ? openedTitle : nil;
}

+ (BOOL)engineGameRunning {
    int (*running)(void) = engineHandle ? dlsym(engineHandle, "wine_process_is_running") : NULL;
    return running && running();
}

+ (BOOL)engineLoaded {
    return engineHandle != NULL || nxHandle != NULL;
}

+ (BOOL)engineJITAttached {
    return engineScriptAttached && JIT26IsLikelyDebuggerKeepAttached();
}

+ (BOOL)releaseEngineJIT {
    NSLog(@"[Games] Asking the engine's JIT script to detach before Java starts");
    JIT26DetachDebugger();
    for (int i = 0; i < 30 && JIT26IsLikelyDebuggerKeepAttached(); i++) usleep(100 * 1000);
    BOOL gone = !JIT26IsLikelyDebuggerKeepAttached();
    if (gone) engineScriptAttached = NO;
    NSLog(@"[Games] Engine JIT script %@", gone ? @"detached" : @"is still attached");
    return gone;
}

// JIT for the engine, by itself, as Play does for Java: Crystall's built-in JIT, else StikDebug. Both get the engine's own
// script (madeira-jit.js): it stays attached and answers the engine's requests, which on devices with TXM is what JIT needs
// (Java's UniversalJIT26.js speaks another protocol). `then` runs on the main queue once JIT is on; Cancel stops waiting.
+ (void)enableJITFrom:(UIViewController *)presenter then:(void (^)(void))then {
    NSData *script = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"madeira-jit.js"]];
    [self enableJITFrom:presenter script:script then:then];
}

// The same with another engine's script (Crystall NX brings its own, MeloNX's universal script)
+ (void)enableJITFrom:(UIViewController *)presenter script:(NSData *)script then:(void (^)(void))then {
    NSURLComponents *stik = [NSURLComponents new];
    stik.scheme = @"stikjit";
    stik.host = @"enable-jit";
    NSMutableArray *items = [NSMutableArray arrayWithObjects:
        [NSURLQueryItem queryItemWithName:@"bundle-id" value:NSBundle.mainBundle.bundleIdentifier],
        [NSURLQueryItem queryItemWithName:@"pid" value:@(getpid()).stringValue], nil];
    if (script) [items addObject:[NSURLQueryItem queryItemWithName:@"script-data" value:[script base64EncodedStringWithOptions:0]]];
    stik.queryItems = items;
    // base64's + and / must reach StikDebug as they are, not as a space
    stik.percentEncodedQuery = [stik.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    NSURL *stikURL = stik.URL;

    __block BOOL waiting = YES;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"launcher.wait_jit.title", nil)
        message:localize(@"crystall.games.jit.waiting", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        waiting = NO;
    }]];
    UIViewController *top = presenter.view.window.rootViewController ?: presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:alert animated:YES completion:nil];

    if (CrystallBuiltInJIT.shouldUse) {
        alert.message = localize(@"crystall.jit.builtin.waiting", nil);
        [CrystallBuiltInJIT enableJITWithScript:script ?: [NSData data] orElse:^(NSString *reason) {
            if (!waiting) return;
            alert.message = [NSString stringWithFormat:localize(@"crystall.jit.builtin.fallback", nil), reason];
            if (stikURL) [UIApplication.sharedApplication openURL:stikURL options:@{} completionHandler:nil];
        }];
    } else if (stikURL) {
        [UIApplication.sharedApplication openURL:stikURL options:@{} completionHandler:nil];
    }
    NSLog(@"[Games] Asking for JIT (%@, script %lu bytes)", CrystallBuiltInJIT.shouldUse ? @"built-in" :
          [NSString stringWithFormat:@"StikDebug: setting %@, helper %d, pairing file %d", getPrefObject(@"debug.jit_method"),
           CrystallBuiltInJIT.helperInstalled, CrystallBuiltInJIT.hasPairingFile], (unsigned long)script.length);

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        while (waiting && !isJITEnabled(false)) usleep(200 * 1000);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!waiting) return;
            waiting = NO;
            // With TXM, JIT means the engine's script is the attached debugger from now on
            if (DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM) && script) engineScriptAttached = YES;
            [alert dismissViewControllerAnimated:YES completion:then];
        });
    });
}

+ (void)openGame:(NSString *)gameID from:(UIViewController *)presenter {
    // Two engines in one app run share signal handlers and libraries: a fresh start first
    if (nxHandle) {
        [self tell:presenter title:localize(@"crystall.switch.restart.title", nil) message:localize(@"crystall.switch.restart.pc", nil)];
        return;
    }
    if (!self.engineInstalled) {
        [self tell:presenter title:localize(@"crystall.games.missing.title", nil)
           message:localize(@"crystall.games.engine.missing", nil)];
        return;
    }
    // The engine is built for iOS 18 and newer (BCD's minimum)
    if (@available(iOS 18.0, *)) {
    } else {
        [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
           message:localize(@"crystall.games.old_ios", nil)];
        return;
    }
    // Steam games start through Valve's own client files: Crystall gets them by itself. Before JIT, whose debugger
    // must not wait minutes for the engine
    static BOOL withoutSteamFiles;
    if (gameID && !withoutSteamFiles && CrystallSteamFiles.needed) {
        [CrystallSteamFiles downloadFrom:presenter then:^{
            withoutSteamFiles = YES; // downloaded, or the player goes on without them
            [self openGame:gameID from:presenter];
        }];
        return;
    }
    // Wine and the x86 translator write their own code at run time, like Java does
    if (!isJITEnabled(false) && !getPrefBool(@"debug.debug_skip_wait_jit")) {
        [self enableJITFrom:presenter then:^{
            [self openGame:gameID from:presenter];
        }];
        return;
    }
    CGInstallVersionAnswer();
    CGPrepareSound();
    if (!engineHandle) {
        NSLog(@"[Games] Loading %@", CGEngineFile);
        CrystallReleaseSwitchAddressSpace(); // Wine needs the address space
        CrystallUpdateGameEntries(); // before the engine reads its library
        // RTLD_GLOBAL: DXMT finds the engine's macdrv functions with dlsym(RTLD_DEFAULT, ...), which in the engine's
        // own app searched the main program (madeira-exports.txt); here the engine is a library, so it must be global
        engineHandle = dlopen(self.enginePath.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
        if (!engineHandle) {
            const char *error = dlerror();
            NSString *why = error ? @(error) : @"?";
            NSLog(@"[Games] The engine did not load: %@", why);
            [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
               message:[NSString stringWithFormat:localize(@"crystall.games.failed", nil), why]];
            return;
        }
    }
    [CrystallSteamFiles installWithEngine:self.enginePath];
    withoutSteamFiles = NO; // the next Play looks again
    Class entry = NSClassFromString(@"CrystallGamesEntry");
    SEL make = NSSelectorFromString(@"makeViewController:");
    if (!entry || ![entry respondsToSelector:make]) {
        [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
           message:[NSString stringWithFormat:localize(@"crystall.games.failed", nil), @"CrystallGamesEntry"]];
        return;
    }
    UIViewController *engine = ((UIViewController *(*)(id, SEL, NSString *))objc_msgSend)(entry, make, gameID);
    if (![engine isKindOfClass:UIViewController.class]) return;
    [self startStreamHost];
    if (@available(iOS 15.0, *)) {
        CrystallGamesContainer *container = [CrystallGamesContainer new];
        container.engine = engine;
        SEL ownBack = NSSelectorFromString(@"hasOwnBackButton");
        container.engineHasBackButton = gameID && [entry respondsToSelector:ownBack]
            && ((BOOL (*)(id, SEL))objc_msgSend)(entry, ownBack);
        container.modalPresentationStyle = UIModalPresentationFullScreen;
        UIViewController *top = presenter.view.window.rootViewController ?: presenter;
        while (top.presentedViewController) top = top.presentedViewController;
        [top presentViewController:container animated:YES completion:nil];
        openedContainer = container;
        openedTitle = @"Steam";
        for (NSDictionary *game in self.games) if ([game[@"id"] isEqual:gameID]) openedTitle = game[@"title"];
    }
}

#pragma mark - Crystall NX: the Switch versions

// Where opening Crystall NX got to, written to disk before each step: when Crystall stops on the way, the next
// Play says which step it was (no log needed)
static NSString *CGNXStepFile(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"Switch"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@".crystallnx-step"];
}

static void CGNXStep(NSString *step) {
    NSLog(@"[Switch] Step: %@", step);
    int fd = open(CGNXStepFile().fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return;
    const char *text = step.UTF8String;
    write(fd, text, strlen(text));
    fsync(fd);
    close(fd);
}

+ (NSString *)switchPath {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:CGNXFile];
}

+ (BOOL)switchInstalled {
    return [NSFileManager.defaultManager fileExistsAtPath:self.switchPath];
}

+ (NSString *)switchVersion {
    if (!self.switchInstalled) return nil;
    NSData *data = [NSData dataWithContentsOfFile:
        [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"CrystallNXEngine.json"]];
    NSDictionary *info = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    id build = [info isKindOfClass:NSDictionary.class] ? info[@"build"] : nil;
    return build ? [NSString stringWithFormat:@"%@", build] : @"?";
}

+ (NSString *)streamPath {
    return [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libcrystallstream.dylib"];
}

+ (BOOL)streamInstalled { return [NSFileManager.defaultManager fileExistsAtPath:self.streamPath]; }

static void *streamHandle;

// The other way round: Steam on the player's PC can connect to the game that runs here, as to any PC with Steam
+ (void)startStreamHost {
    if (!self.streamInstalled) return;
    if (!streamHandle) streamHandle = dlopen(self.streamPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    Class host = NSClassFromString(@"CrystallStreamHost");
    SEL start = NSSelectorFromString(@"startInDrive:strings:");
    if (![host respondsToSelector:start]) return;
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *(^strings)(NSString *) = ^(NSString *key) { return localize(key, nil); };
    ((void (*)(id, SEL, NSString *, id))objc_msgSend)(host, start, [docs stringByAppendingPathComponent:@"wine/drive_c"], strings);
}

+ (void)openStream:(NSString *)gameID from:(UIViewController *)presenter {
    for (NSDictionary *game in self.games) {
        if ([game[@"id"] isEqual:gameID]) [self streamFromPC:game[@"steam"] from:presenter];
    }
}

+ (void)streamFromPC:(NSString *)what from:(UIViewController *)presenter {
    [self stream:@"makeViewController:strings:" from:presenter with:^UIViewController *(id entry, SEL make, id strings) {
        return ((UIViewController *(*)(id, SEL, NSString *, id))objc_msgSend)(entry, make, what, strings);
    }];
}

+ (void)showWire:(id)wire name:(NSString *)name from:(UIViewController *)presenter {
    [self stream:@"makeWatchController:name:strings:" from:presenter with:^UIViewController *(id entry, SEL make, id strings) {
        return ((UIViewController *(*)(id, SEL, id, NSString *, id))objc_msgSend)(entry, make, wire, name, strings);
    }];
}

+ (void)stream:(NSString *)maker from:(UIViewController *)presenter with:(UIViewController *(^)(id entry, SEL make, id strings))with {
    if (!self.streamInstalled) {
        [self tell:presenter title:localize(@"crystall.games.missing.title", nil) message:localize(@"crystall.stream.missing", nil)];
        return;
    }
    CGPrepareSound();
    if (!streamHandle) streamHandle = dlopen(self.streamPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    const char *error = streamHandle ? NULL : dlerror();
    Class entry = NSClassFromString(@"CrystallStreamEntry");
    SEL make = NSSelectorFromString(maker);
    if (!entry || ![entry respondsToSelector:make]) {
        [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
           message:[NSString stringWithFormat:localize(@"crystall.stream.failed.load", nil), error ? @(error) : @"CrystallStreamEntry"]];
        return;
    }
    NSString *(^strings)(NSString *) = ^(NSString *key) { return localize(key, nil); };
    UIViewController *screen = with(entry, make, strings);
    UIViewController *top = presenter.view.window.rootViewController ?: presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:screen animated:YES completion:nil];
}

+ (void)openSwitchGame:(NSString *)gameID from:(UIViewController *)presenter {
    if (!self.switchInstalled) {
        [self tell:presenter title:localize(@"crystall.games.missing.title", nil) message:localize(@"crystall.switch.missing", nil)];
        return;
    }
    if (engineHandle) {
        [self tell:presenter title:localize(@"crystall.switch.restart.title", nil) message:localize(@"crystall.switch.restart.switch", nil)];
        return;
    }
    // Crystall stopped while opening Crystall NX last time: say where. Only on the first Play of this app run,
    // before this run writes steps of its own (coming back from StikDebug calls this again with step 4 written)
    static BOOL checkedStep;
    NSString *last = checkedStep ? nil : [NSString stringWithContentsOfFile:CGNXStepFile() encoding:NSUTF8StringEncoding error:nil];
    checkedStep = YES;
    if (last.length && ![last isEqualToString:@"ok"]) {
        [NSFileManager.defaultManager removeItemAtPath:CGNXStepFile() error:nil];
        [self tell:presenter title:localize(@"crystall.switch.stopped.title", nil)
           message:[NSString stringWithFormat:localize(@"crystall.switch.stopped", nil), last]];
        return;
    }
    if (!nxHandle) {
        CGNXStep(@"1 loading the engine");
        NSLog(@"[Switch] Loading %@", CGNXFile);
        nxHandle = dlopen(self.switchPath.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
        if (!nxHandle) {
            const char *error = dlerror();
            NSString *why = error ? @(error) : @"?";
            NSLog(@"[Switch] Crystall NX did not load: %@", why);
            [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
               message:[NSString stringWithFormat:localize(@"crystall.switch.failed", nil), why]];
            return;
        }
    }
    CGNXStep(@"2 finding CrystallNXEntry");
    Class entry = NSClassFromString(@"CrystallNXEntry");
    SEL make = NSSelectorFromString(@"makeViewController:");
    if (!entry || ![entry respondsToSelector:make]) {
        [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
           message:[NSString stringWithFormat:localize(@"crystall.switch.failed", nil), @"CrystallNXEntry"]];
        return;
    }
    // The emulator writes its own code at run time: JIT first, with Crystall NX's script (on devices with TXM the
    // script stays attached and answers the emulator's requests)
    if (!isJITEnabled(false) && !getPrefBool(@"debug.debug_skip_wait_jit")) {
        CGNXStep(@"3 reading the JIT script");
        // Crystall's universal script, the one Java uses: the same commands as MeloNX's (0xf00d with x16, 0x68,
        // 0x69), and it passes other signals on to the app. MeloNX's older script did not (Crystall then stopped
        // while it attached, 1.0b40-1.0b42). Like MeloNX and Java, only devices with TXM get a script.
        NSData *script = nil;
        if (DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
            script = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]];
        }
        CGNXStep(@"4 asking for JIT");
        [self enableJITFrom:presenter script:script then:^{
            [self openSwitchGame:gameID from:presenter];
        }];
        return;
    }
    CGNXStep(@"5 starting Crystall NX");
    CGPrepareSound();
    UIViewController *screen = ((UIViewController *(*)(id, SEL, NSString *))objc_msgSend)(entry, make, gameID);
    if (![screen isKindOfClass:UIViewController.class]) return;
    CGNXStep(@"6 showing the Switch screen");
    CrystallGamesContainer *container = [CrystallGamesContainer new];
    container.engine = screen;
    container.engineHasBackButton = YES;
    container.modalPresentationStyle = UIModalPresentationFullScreen;
    UIViewController *top = presenter.view.window.rootViewController ?: presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    // Crystall NX goes on with steps 7-12 and writes "ok" once its screen is set up
    [top presentViewController:container animated:YES completion:nil];
}

@end
