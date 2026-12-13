#import "CrystallGames.h"
#import "utils.h"
#import <dlfcn.h>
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
@end

@implementation CrystallGamesContainer

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    [self addChildViewController:self.engine];
    self.engine.view.frame = self.view.bounds;
    self.engine.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.engine.view];
    [self.engine didMoveToParentViewController:self];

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

#pragma mark - A game's page in the sidebar

API_AVAILABLE(ios(15.0))
@interface CrystallGamePage : UIViewController
@property(nonatomic) NSDictionary *game;
@end

@implementation CrystallGamePage

- (NSString *)imageName { return self.game[@"symbol"]; }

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

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.game[@"title"];
    // See-through, like the other pages over the Home background
    self.view.backgroundColor = UIColor.clearColor;

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    NSString *title = self.game[@"title"];
    UIImageView *symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:self.game[@"symbol"]
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightSemibold]]];
    symbol.tintColor = CGAccent();
    symbol.contentMode = UIViewContentModeScaleAspectFit;
    UILabel *heading = [self label:title style:UIFontTextStyleLargeTitle weight:UIFontWeightBold color:UIColor.labelColor];
    UILabel *kind = [self label:localize(@"crystall.games.kind", nil) style:UIFontTextStyleSubheadline
                         weight:UIFontWeightMedium color:UIColor.secondaryLabelColor];
    UIStackView *titles = [[UIStackView alloc] initWithArrangedSubviews:@[heading, kind]];
    titles.axis = UILayoutConstraintAxisVertical;
    titles.spacing = 2;
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[symbol, titles]];
    header.spacing = 16;
    header.alignment = UIStackViewAlignmentCenter;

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
            [CrystallGames openGame:weakSelf.game[@"id"] from:weakSelf];
        }]];
    [play.heightAnchor constraintGreaterThanOrEqualToConstant:54].active = YES;

    // Steam store page
    UIButtonConfiguration *steamConfig = [UIButtonConfiguration tintedButtonConfiguration];
    steamConfig.title = localize(@"crystall.games.steam", nil);
    steamConfig.image = [UIImage systemImageNamed:@"cart"];
    steamConfig.imagePadding = 8;
    steamConfig.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    steamConfig.baseForegroundColor = CGAccent();
    UIButton *steam = [UIButton buttonWithConfiguration:steamConfig primaryAction:
        [UIAction actionWithHandler:^(UIAction *action) {
            NSString *appID = weakSelf.game[@"steam"];
            // Minecraft Dungeons II's App ID is not known yet: search the store for it
            NSString *link = appID.length
                ? [NSString stringWithFormat:@"https://store.steampowered.com/app/%@/", appID]
                : [@"https://store.steampowered.com/search/?term=" stringByAppendingString:
                   [weakSelf.game[@"title"] stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
            openLink(weakSelf, [NSURL URLWithString:link]);
        }]];

    UIView *how = [self card:@[
        [self label:localize(@"crystall.games.how", nil) style:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:UIColor.labelColor],
        [self stepRow:@"cart" text:[NSString stringWithFormat:localize(@"crystall.games.step.steam", nil), title]],
        [self stepRow:@"bolt.fill" text:localize(@"crystall.games.step.jit", nil)],
        [self stepRow:@"play.circle" text:[NSString stringWithFormat:localize(@"crystall.games.step.play", nil), title]],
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

    UIStackView *page = [[UIStackView alloc] initWithArrangedSubviews:@[header, play, steam, how, state]];
    page.axis = UILayoutConstraintAxisVertical;
    page.spacing = 16;
    [page setCustomSpacing:24 afterView:header];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:page];

    UILayoutGuide *content = scroll.contentLayoutGuide, *frame = scroll.frameLayoutGuide;
    NSLayoutConstraint *maxWidth = [page.widthAnchor constraintLessThanOrEqualToConstant:640];
    NSLayoutConstraint *fill = [page.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-40];
    fill.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [page.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [page.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [page.centerXAnchor constraintEqualToAnchor:frame.centerXAnchor],
        [page.widthAnchor constraintLessThanOrEqualToAnchor:frame.widthAnchor constant:-40],
        maxWidth, fill,
    ]];
}

@end

#pragma mark -

@implementation CrystallGames

+ (NSArray<NSDictionary *> *)games {
    return @[
        @{@"id": @"minecraft-legends", @"title": @"Minecraft Legends", @"steam": @"1928870",
          @"symbol": @"flag.fill", @"note": @"crystall.games.note.legends"},
        @{@"id": @"minecraft-dungeons", @"title": @"Minecraft Dungeons", @"steam": @"1672970",
          @"symbol": @"shield.fill", @"note": @"crystall.games.note.dungeons"},
        @{@"id": @"minecraft-dungeons-2", @"title": @"Minecraft Dungeons II", @"steam": @"",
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

+ (void)openGame:(NSString *)gameID from:(UIViewController *)presenter {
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
    // Wine and the x86 translator write their own code at run time, like Java does
    if (!isJITEnabled(false)) {
        [self tell:presenter title:localize(@"crystall.games.nojit.title", nil)
           message:localize(@"crystall.games.nojit", nil)];
        return;
    }
    CGInstallVersionAnswer();
    if (!engineHandle) {
        NSLog(@"[Games] Loading %@", CGEngineFile);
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
    Class entry = NSClassFromString(@"CrystallGamesEntry");
    SEL make = NSSelectorFromString(@"makeViewController:");
    if (!entry || ![entry respondsToSelector:make]) {
        [self tell:presenter title:localize(@"crystall.games.failed.title", nil)
           message:[NSString stringWithFormat:localize(@"crystall.games.failed", nil), @"CrystallGamesEntry"]];
        return;
    }
    UIViewController *engine = ((UIViewController *(*)(id, SEL, NSString *))objc_msgSend)(entry, make, gameID);
    if (![engine isKindOfClass:UIViewController.class]) return;
    if (@available(iOS 15.0, *)) {
        CrystallGamesContainer *container = [CrystallGamesContainer new];
        container.engine = engine;
        container.modalPresentationStyle = UIModalPresentationFullScreen;
        UIViewController *top = presenter.view.window.rootViewController ?: presenter;
        while (top.presentedViewController) top = top.presentedViewController;
        [top presentViewController:container animated:YES completion:nil];
    }
}

@end
