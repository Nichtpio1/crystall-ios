#import <GameController/GameController.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <WebKit/WebKit.h>
#import <objc/message.h>

#import "CrystallControllerNav.h"
#import "CrystallPadKeyboard.h"
#import "CrystallFocusStyle.h"
#import "CrystallGames.h"
#import "CrystallWorldViewer.h"
#import "JavaGUIViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherSplitViewController.h"
#import "PLPrefTableViewController.h"
#import "utils.h"

typedef NS_ENUM(NSInteger, CNButton) {
    CNUp, CNDown, CNLeft, CNRight,
    CNA, CNB, CNX, CNY,
    CNLB, CNRB, CNLT, CNRT,
    CNMenu, CNOptions,
    CNCount
};

static NSString *const CNNames[CNCount] = {
    @"up", @"down", @"left", @"right", @"a", @"b", @"x", @"y",
    @"lb", @"rb", @"lt", @"rt", @"menu", @"options"
};

// The sidebar rows that are pages (LB/RB go through these): Home, Mods & more, Profiles, the Minecraft
// games, Settings. They come first; the rows after them (custom controls, run a .jar, send logs) are actions.
static NSInteger CNPageCount(id menu) {
    NSArray *options = nil;
    @try {
        options = [menu valueForKey:@"options"];
    } @catch (NSException *e) {
        return 4;
    }
    if (![options isKindOfClass:NSArray.class]) return 4;
    NSInteger pages = 0;
    for (id item in options) {
        id pagesOfItem = nil;
        @try { pagesOfItem = [item valueForKey:@"vcArray"]; } @catch (NSException *e) {}
        if (!pagesOfItem) break;
        pages++;
    }
    return pages > 0 ? pages : 4;
}

// AWT key codes for the Java window
enum { CNVKEnter = 0x0A, CNVKTab = 0x09, CNVKEscape = 0x1B, CNVKLeft = 0x25, CNVKUp = 0x26, CNVKRight = 0x27, CNVKDown = 0x28 };

#pragma mark - Small helpers

static void CNPerformMenuAction(UIAction *action, id sender) {
    SEL perform = NSSelectorFromString(@"performWithSender:target:");
    if ([action respondsToSelector:perform]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(action, perform, sender, nil);
        return;
    }
    @try {
        void (^handler)(UIAction *) = [action valueForKey:@"handler"];
        if (handler) handler(action);
    } @catch (NSException *e) {}
}

static UIView *CNFindView(UIView *root, BOOL (^match)(UIView *)) {
    if (!root || root.hidden || root.alpha < 0.01) return nil;
    if (match(root)) return root;
    for (UIView *sub in root.subviews.reverseObjectEnumerator) {
        UIView *found = CNFindView(sub, match);
        if (found) return found;
    }
    return nil;
}

static BOOL CNIsShown(UIView *view) {
    if (!view.window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
    }
    return YES;
}

// A readable name for a bar button without a title
static NSString *CNBarItemName(UIBarButtonItem *item) {
    if (item.title.length) return item.title;
    if (item.accessibilityLabel.length) return item.accessibilityLabel;
    UIButton *button = [item.customView isKindOfClass:UIButton.class] ? (UIButton *)item.customView : nil;
    if (button.currentTitle.length) return button.currentTitle;
    if (button.accessibilityLabel.length) return button.accessibilityLabel;
    @try {
        NSInteger system = [[item valueForKey:@"isSystemItem"] boolValue] ? [[item valueForKey:@"systemItem"] integerValue] : -1;
        switch (system) {
            case UIBarButtonSystemItemDone: return localize(@"Done", nil);
            case UIBarButtonSystemItemCancel: return localize(@"Cancel", nil);
            case UIBarButtonSystemItemEdit: return localize(@"Edit", nil);
            case UIBarButtonSystemItemSave: return localize(@"Save", nil);
            case UIBarButtonSystemItemAdd: return @"+";
            case UIBarButtonSystemItemTrash: return localize(@"Delete", nil);
            case UIBarButtonSystemItemRefresh: return @"↻";
            case UIBarButtonSystemItemAction: return localize(@"Share", nil);
            default: break;
        }
    } @catch (NSException *e) {}
    // SF Symbols name themselves in their description: "symbol(system: plus)"
    UIImage *image = item.image ?: button.currentImage;
    NSString *description = image.description;
    NSRange start = [description rangeOfString:@"system: "];
    if (start.location != NSNotFound) {
        NSString *rest = [description substringFromIndex:NSMaxRange(start)];
        NSRange end = [rest rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@")>"]];
        NSString *symbol = end.location != NSNotFound ? [rest substringToIndex:end.location] : rest;
        NSDictionary *names = @{
            @"plus": @"+", @"questionmark.circle": @"?", @"square.and.arrow.up": localize(@"Share", nil),
            @"trash": localize(@"Delete", nil), @"xmark": localize(@"Close", nil), @"pencil": localize(@"Edit", nil),
            @"arrow.clockwise": @"↻", @"folder": @"📁", @"ellipsis.circle": @"…", @"ellipsis": @"…"
        };
        for (NSString *prefix in names) {
            if ([symbol hasPrefix:prefix]) return names[prefix];
        }
        return [symbol stringByReplacingOccurrencesOfString:@"." withString:@" "];
    }
    return @"•";
}

#pragma mark - Touches hide the focus ring

@interface CNTouchWatcher : UIGestureRecognizer<UIGestureRecognizerDelegate>
@property(nonatomic, copy) void (^touched)(void);
@end

@implementation CNTouchWatcher
- (instancetype)init {
    self = [super initWithTarget:nil action:nil];
    self.cancelsTouchesInView = NO;
    self.delaysTouchesBegan = NO;
    self.delaysTouchesEnded = NO;
    self.delegate = self;
    return self;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.touched) self.touched();
    self.state = UIGestureRecognizerStateFailed;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    return YES;
}
@end

#pragma mark - The navigator

@interface CrystallControllerNav ()
@property(nonatomic) CADisplayLink *link;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic) BOOL sidebarFocused;
@property(nonatomic, weak) UITableView *table;
@property(nonatomic) NSIndexPath *row;
@property(nonatomic, weak) UIView *control;
@property(nonatomic, weak) UIAlertController *alert;
@property(nonatomic) NSInteger alertIndex;
@property(nonatomic) CrystallFocusRingView *ring;
@property(nonatomic) UILabel *hint;
@property(nonatomic) BOOL ringShown;
@property(nonatomic) BOOL touchedSinceUse;
@property(nonatomic) CFTimeInterval lastUse, lastScroll, hintShown;
@property(nonatomic) BOOL watching;
// A presentation that never finishes must not block the controller for good
@property(nonatomic) CFTimeInterval transitionSince, lastClaim, lastTick, lastStickNote, lastNames;
@property(nonatomic) BOOL stickWasOut, ringMissingNoted;
// The text field the controller keyboard was last closed on: not opened again for it right away
@property(nonatomic, weak) UIResponder *closedField;
@property(nonatomic) CFTimeInterval closedFieldAt;
@property(nonatomic) BOOL sidebarWasVisible;
// The last presses and what became of them, for "Controller log.txt" in the Files app
@property(nonatomic) NSMutableArray<NSString *> *events;
@property(nonatomic, copy) NSString *lastControllers, *lastMissing;
@end

static CrystallControllerNav *sharedNav;

@implementation CrystallControllerNav {
    BOOL _down[CNCount];
    CFTimeInterval _repeatAt[CNCount];
    BOOL _inLauncher;
}

+ (void)start {
    if (sharedNav) return;
    sharedNav = [CrystallControllerNav new];
    [NSNotificationCenter.defaultCenter addObserver:sharedNav selector:@selector(controllersChanged) name:GCControllerDidConnectNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:sharedNav selector:@selector(controllersChanged) name:GCControllerDidDisconnectNotification object:nil];
    [sharedNav controllersChanged];
    [NSNotificationCenter.defaultCenter addObserver:sharedNav selector:@selector(writeLog) name:UIApplicationWillResignActiveNotification object:nil];
}

#pragma mark The log

- (void)note:(NSString *)text {
    if (!self.events) self.events = [NSMutableArray new];
    static NSDateFormatter *clock;
    if (!clock) {
        clock = [NSDateFormatter new];
        clock.dateFormat = @"HH:mm:ss.SSS";
    }
    [self.events addObject:[NSString stringWithFormat:@"%@ %@", [clock stringFromDate:NSDate.date], text]];
    if (self.events.count > 400) [self.events removeObjectsInRange:NSMakeRange(0, self.events.count - 400)];
}

- (void)writeLog {
    if (self.events.count == 0) return;
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!documents) return;
    NSString *text = [NSString stringWithFormat:@"Crystall controller log (newest last)\n\n%@\n", [self.events componentsJoinedByString:@"\n"]];
    [text writeToFile:[documents stringByAppendingPathComponent:@"Controller log.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (NSString *)describeTop:(UIViewController *)top split:(LauncherSplitViewController *)split {
    NSString *mode = @[@"auto", @"secondaryOnly", @"oneBeside", @"oneOver", @"twoBeside", @"twoOver", @"twoDisplaceSecondary"][MIN((NSUInteger)split.displayMode, 6)];
    return [NSString stringWithFormat:@"top=%@ screen=%@ sidebar=%@%@ mode=%@", top == split ? @"launcher" : NSStringFromClass(top.class),
        NSStringFromClass([self screenFor:top split:split].class), self.sidebarFocused ? @"focused" : @"not focused",
        [self sidebarVisibleIn:split] ? @",shown" : @",hidden", mode];
}

+ (BOOL)isActive {
    return sharedNav && sharedNav.lastUse > 0 && !sharedNav.touchedSinceUse;
}

- (void)controllersChanged {
    BOOL any = [self gamepad] != nil;
    if (any && !self.link) {
        self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        // As often as the screen allows (120 times a second on ProMotion), so quick flicks are caught
        if (@available(iOS 15.0, *)) self.link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!any && self.link) {
        [self.link invalidate];
        self.link = nil;
        [self hideRing];
        BOOL wasActive = CrystallControllerNav.isActive;
        self.lastUse = 0;
        if (wasActive) [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
    }
}

// Every connected controller: input from any of them counts (GCController.current was sometimes
// another controller than the one in use, and then nothing moved)
- (NSArray<GCExtendedGamepad *> *)gamepads {
    NSMutableArray *pads = [NSMutableArray new];
    for (GCController *controller in GCController.controllers) {
        if (controller.extendedGamepad) [pads addObject:controller.extendedGamepad];
    }
    return pads;
}

- (GCExtendedGamepad *)gamepad {
    GCController *current = nil;
    if (@available(iOS 14.0, *)) current = GCController.current;
    if (current.extendedGamepad) return current.extendedGamepad;
    for (GCController *controller in GCController.controllers) {
        if (controller.extendedGamepad) return controller.extendedGamepad;
    }
    return nil;
}

#pragma mark Where the launcher is

// Since iPadOS 18 the system may hand controller input to the views themselves (the sidebar list,
// for example) instead of to the Game Controller framework, and then this navigator saw nothing for
// seconds at a time. A GCEventInteraction on each window claims the controller for the framework.
- (void)claimControllerIn:(UIWindowScene *)scene {
    CFTimeInterval t = CACurrentMediaTime();
    if (t - self.lastClaim < 1) return;
    self.lastClaim = t;
    if (@available(iOS 18.0, *)) {
        NSInteger added = 0;
        for (UIWindow *window in scene.windows) {
            BOOL has = NO;
            for (id<UIInteraction> interaction in window.interactions) {
                if ([interaction isKindOfClass:GCEventInteraction.class]) has = YES;
            }
            if (has) continue;
            GCEventInteraction *interaction = [GCEventInteraction new];
            interaction.handledEventTypes = GCUIEventTypeGamepad;
            [window addInteraction:interaction];
            added++;
        }
        if (added) [self note:[NSString stringWithFormat:@"controller claimed for %ld more window(s)", (long)added]];
    }
}

- (UIWindowScene *)activeScene {
    UIWindowScene *inactive = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
        // On screen but not in front (a banner, or another window picked last): still the launcher's
        if (scene.activationState == UISceneActivationStateForegroundInactive && !inactive) inactive = (UIWindowScene *)scene;
    }
    return inactive;
}

- (LauncherSplitViewController *)launcherInScene:(UIWindowScene *)scene window:(UIWindow **)windowOut {
    for (UIWindow *window in scene.windows) {
        if ([window.rootViewController isKindOfClass:LauncherSplitViewController.class] && !window.hidden) {
            if (windowOut) *windowOut = window;
            return (LauncherSplitViewController *)window.rootViewController;
        }
    }
    return nil;
}

// The view controller on top: alerts shown in their own window (showDialog) count too
- (UIViewController *)topIn:(UIWindowScene *)scene split:(LauncherSplitViewController *)split {
    UIViewController *top = split;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    for (UIWindow *window in scene.windows) {
        if (window.isKeyWindow && window.rootViewController != split) {
            UIViewController *other = window.rootViewController.presentedViewController;
            if ([other isKindOfClass:UIAlertController.class] && !other.isBeingDismissed) return other;
        }
    }
    return top;
}

- (UINavigationController *)detailNavIn:(LauncherSplitViewController *)split {
    id last = split.viewControllers.lastObject;
    return [last isKindOfClass:UINavigationController.class] ? last : nil;
}

- (UINavigationController *)sidebarNavIn:(LauncherSplitViewController *)split {
    if (split.viewControllers.count < 2) return nil;   // collapsed on a narrow screen
    id first = split.viewControllers.firstObject;
    return [first isKindOfClass:UINavigationController.class] ? first : nil;
}

// Whether the sidebar can be seen right now (it is usually tucked away off screen)
- (BOOL)sidebarVisibleIn:(LauncherSplitViewController *)split {
    UINavigationController *sidebar = [self sidebarNavIn:split];
    UIView *view = sidebar.topViewController.view;
    if (!sidebar || !CNIsShown(view) || split.displayMode == UISplitViewControllerDisplayModeSecondaryOnly) return NO;
    CGRect onScreen = CGRectIntersection([view convertRect:view.bounds toView:nil], view.window.bounds);
    return !CGRectIsNull(onScreen) && onScreen.size.width > 60;
}

- (UIViewController *)screenFor:(UIViewController *)top split:(LauncherSplitViewController *)split {
    if (top == split) {
        UINavigationController *nav = self.sidebarFocused ? [self sidebarNavIn:split] : nil;
        if (!nav) nav = [self detailNavIn:split];
        return nav.topViewController ?: split;
    }
    if ([top isKindOfClass:UINavigationController.class]) {
        return ((UINavigationController *)top).topViewController ?: top;
    }
    return top;
}

- (UIResponder *)firstResponderIn:(UIWindowScene *)scene {
    SEL selector = NSSelectorFromString(@"firstResponder");
    for (UIWindow *window in scene.windows) {
        if (window.isKeyWindow && [window respondsToSelector:selector]) {
            return ((id (*)(id, SEL))objc_msgSend)(window, selector);
        }
    }
    return nil;
}

#pragma mark Every frame

- (void)tick:(CADisplayLink *)link {
    NSArray<GCExtendedGamepad *> *pads = [self gamepads];
    // Only for the log: once a second is enough, this also runs while a game is on
    if (link.timestamp - self.lastNames >= 1) {
        self.lastNames = link.timestamp;
        NSMutableArray *names = [NSMutableArray new];
        for (GCController *controller in GCController.controllers) {
            BOOL current = NO;
            if (@available(iOS 14.0, *)) current = controller == GCController.current;
            [names addObject:[NSString stringWithFormat:@"%@%@%@", controller.vendorName ?: @"?", controller.extendedGamepad ? @"" : @" (no gamepad)", current ? @" (current)" : @""]];
        }
        NSString *controllers = [names componentsJoinedByString:@", "];
        if (![controllers isEqualToString:self.lastControllers ?: @""]) {
            self.lastControllers = controllers;
            [self note:[NSString stringWithFormat:@"controllers: %@", controllers.length ? controllers : @"none"]];
        }
    }
    UIWindowScene *scene = [self activeScene];
    UIWindow *window = nil;
    LauncherSplitViewController *split = scene ? [self launcherInScene:scene window:&window] : nil;
    if (pads.count == 0 || !split) {
        // The game (or nothing) is on screen: the game's own controller code is in charge
        NSString *missing = pads.count == 0 ? @"no controller" : (scene ? @"launcher not on screen" : @"Crystall not in front");
        if (_inLauncher && ![missing isEqualToString:self.lastMissing ?: @""]) [self note:[NSString stringWithFormat:@"stopped: %@", missing]];
        self.lastMissing = missing;
        _inLauncher = NO;
        [self hideRing];
        return;
    }
    self.lastMissing = nil;
    [self claimControllerIn:scene];
    if (window != self.window) {
        self.window = window;
        CNTouchWatcher *watcher = [CNTouchWatcher new];
        __weak CrystallControllerNav *weakSelf = self;
        watcher.touched = ^{ [weakSelf screenTouched]; };
        [window addGestureRecognizer:watcher];
    }

    UIViewController *top = [self topIn:scene split:split];
    if (!top.isBeingPresented && !top.isBeingDismissed) self.transitionSince = 0;
    if ([top isKindOfClass:CrystallWorldViewer.class]) {
        // It takes the controller itself. A button still held when it closes does nothing here (as after the game)
        _inLauncher = NO;
        [self hideRing];
        return;
    }
    if (![top isKindOfClass:UIAlertController.class] && [CrystallGames gameRunningIn:scene]) {
        // Legends, Dungeons or a Switch game is over the launcher: the controller is the game's alone. Without this the
        // ring lay over the game and its buttons (ZR scrolls a page) also worked the page behind it
        if (_inLauncher) [self note:@"stopped: a game is running"];
        _inLauncher = NO;
        [self hideRing];
        return;
    }
    BOOL java = [top isKindOfClass:JavaGUIViewController.class] ||
        ([top isKindOfClass:UINavigationController.class] && [((UINavigationController *)top).topViewController isKindOfClass:JavaGUIViewController.class]);
    JavaGUIViewController *javaVC = java ? ([top isKindOfClass:JavaGUIViewController.class] ? (id)top : (id)((UINavigationController *)top).topViewController) : nil;

    BOOL now[CNCount];
    memset(now, 0, sizeof(now));
    // The strongest stick of all controllers, and any button pressed on any of them
    float lx = 0, ly = 0, ry = 0;
    for (GCExtendedGamepad *pad in pads) {
        float x = pad.leftThumbstick.xAxis.value, y = pad.leftThumbstick.yAxis.value;
        if (x * x + y * y > lx * lx + ly * ly) {
            lx = x;
            ly = y;
        }
        if (fabsf(pad.rightThumbstick.yAxis.value) > fabsf(ry)) ry = pad.rightThumbstick.yAxis.value;
        now[CNUp] |= pad.dpad.up.isPressed;
        now[CNDown] |= pad.dpad.down.isPressed;
        now[CNLeft] |= pad.dpad.left.isPressed;
        now[CNRight] |= pad.dpad.right.isPressed;
        now[CNA] |= pad.buttonA.isPressed;
        now[CNB] |= pad.buttonB.isPressed;
        now[CNX] |= pad.buttonX.isPressed;
        now[CNY] |= pad.buttonY.isPressed;
        now[CNLB] |= pad.leftShoulder.isPressed;
        now[CNRB] |= pad.rightShoulder.isPressed;
        now[CNLT] |= pad.leftTrigger.isPressed;
        now[CNRT] |= pad.rightTrigger.isPressed;
        now[CNMenu] |= pad.buttonMenu.isPressed;
        now[CNOptions] |= pad.buttonOptions.isPressed;
    }
    float up = java ? 0 : ly, side = java ? 0 : lx;
    // For the log: the app was busy (no frame for a while), and stick pushes as they come in
    CFTimeInterval tickNow = CACurrentMediaTime();
    if (self.lastTick > 0 && tickNow - self.lastTick > 0.15) {
        [self note:[NSString stringWithFormat:@"  (app busy: no frame for %.0f ms)", (tickNow - self.lastTick) * 1000]];
    }
    self.lastTick = tickNow;
    BOOL stickOut = lx * lx + ly * ly > 0.5 * 0.5;
    if (stickOut && !self.stickWasOut && tickNow - self.lastStickNote > 0.05) {
        self.lastStickNote = tickNow;
        [self note:[NSString stringWithFormat:@"  stick pushed (%.2f, %.2f)", lx, ly]];
    }
    self.stickWasOut = stickOut;
    now[CNUp] |= up > (_down[CNUp] ? 0.35 : 0.6);
    now[CNDown] |= up < -(_down[CNDown] ? 0.35 : 0.6);
    now[CNLeft] |= side < -(_down[CNLeft] ? 0.35 : 0.6);
    now[CNRight] |= side > (_down[CNRight] ? 0.35 : 0.6);

    if (!_inLauncher) {
        // Just back from the game: buttons still held from playing must not do anything here
        _inLauncher = YES;
        memcpy(_down, now, sizeof(now));
        return;
    }

    CFTimeInterval t = CACurrentMediaTime();
    for (NSInteger i = 0; i < CNCount; i++) {
        BOOL repeats = i <= CNRight || i == CNLT || i == CNRT;
        if (now[i] && !_down[i]) {
            _down[i] = YES;
            _repeatAt[i] = t + 0.38;
            [self press:(CNButton)i scene:scene split:split top:top java:javaVC];
        } else if (now[i] && repeats && t >= _repeatAt[i]) {
            _repeatAt[i] = t + 0.085;
            [self press:(CNButton)i scene:scene split:split top:top java:javaVC];
        } else if (!now[i] && _down[i]) {
            _down[i] = NO;
            if (javaVC) [self javaRelease:(CNButton)i java:javaVC];
        }
    }

    // Sticks that move smoothly: the Java mouse pointer, and scrolling with the right stick
    CFTimeInterval dt = MIN(0.05, link.duration > 0 ? link.duration : 1.0 / 60);
    if (javaVC) {
        float x = lx, y = ly;
        float strength = sqrtf(x * x + y * y);
        if (strength > 0.15) {
            float speed = 260 + 1100 * powf((strength - 0.15) / 0.85, 1.6);
            [javaVC controllerMoveCursorBy:CGPointMake(x / strength * speed * dt, -y / strength * speed * dt)];
            [self used];
        }
    } else {
        float scroll = ry;
        if (fabsf(scroll) > 0.2 && t - self.lastScroll > 1.0 / 30) {
            self.lastScroll = t;
            [self scrollBy:-scroll * 1500 * (1.0 / 30) top:top split:split];
            [self used];
        }
    }

    // A text field got the focus from a controller press: type with the controller keyboard
    if (!CrystallPadKeyboard.current && !self.touchedSinceUse && self.lastUse > 0 && t - self.lastUse < 1.5) {
        UIResponder *responder = [self firstResponderIn:scene];
        BOOL justClosed = responder == self.closedField && t - self.closedFieldAt < 3;
        if (([responder isKindOfClass:UITextField.class] || [responder isKindOfClass:UITextView.class]) &&
            responder.inputView == nil && !justClosed) {
            [self typeInto:(UIResponder<UIKeyInput> *)responder window:((UIView *)responder).window];
        }
    }

    [self updateRingWithTop:top split:split];
}

- (void)used {
    BOOL wasActive = CrystallControllerNav.isActive;
    CFTimeInterval t = CACurrentMediaTime();
    if (t - self.lastUse > 300 || !wasActive) [self showHint];
    self.lastUse = t;
    self.touchedSinceUse = NO;
    if (!wasActive) {
        [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
    }
}

- (void)screenTouched {
    BOOL wasActive = CrystallControllerNav.isActive;
    if (!self.touchedSinceUse) [self note:@"screen touched: focus box hidden until the next press"];
    self.touchedSinceUse = YES;
    [self hideRing];
    if (wasActive) {
        [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
    }
}

#pragma mark Buttons

- (void)press:(CNButton)button scene:(UIWindowScene *)scene split:(LauncherSplitViewController *)split top:(UIViewController *)top java:(JavaGUIViewController *)javaVC {
    BOOL wasHidden = !self.ringShown || self.touchedSinceUse;
    [self used];
    NSString *name = CNNames[button];
    if (top.isBeingPresented || top.isBeingDismissed) {
        CFTimeInterval t = CACurrentMediaTime();
        if (self.transitionSince == 0) self.transitionSince = t;
        // Half a second for an animation; one stuck for longer is ignored
        if (t - self.transitionSince < 0.6) {
            [self note:[NSString stringWithFormat:@"%@: waits, %@ is opening or closing", name, NSStringFromClass(top.class)]];
            return;
        }
        [self note:[NSString stringWithFormat:@"%@: %@ stuck opening or closing, ignored", name, NSStringFromClass(top.class)]];
    }
    [self note:[NSString stringWithFormat:@"%@: %@", name, [self describeTop:top split:split]]];

    // The controller keyboard is open: it gets every button
    CrystallPadKeyboard *keyboard = CrystallPadKeyboard.current;
    if (keyboard) {
        [self note:@"  -> controller keyboard"];
        [keyboard press:CNNames[button]];
        return;
    }

    if (javaVC) {
        [self note:@"  -> Java window"];
        [self javaPress:button java:javaVC];
        return;
    }

    // A picker wheel (the version list of a profile, for example) or the keyboard is open
    UIResponder *responder = [self firstResponderIn:scene];
    if ([responder isKindOfClass:UITextField.class] || [responder isKindOfClass:UITextView.class]) {
        UIPickerView *picker = [responder.inputView isKindOfClass:UIPickerView.class] ? (UIPickerView *)responder.inputView : nil;
        if (picker) {
            [self note:@"  -> picker wheel"];
            [self picker:picker of:responder press:button];
            return;
        }
        if (button == CNB || button == CNMenu) {
            [responder resignFirstResponder];
            return;
        }
    }

    if ([top isKindOfClass:UIAlertController.class]) {
        [self note:@"  -> menu or alert"];
        [self alert:(UIAlertController *)top press:button];
        return;
    }

    // Screens a controller cannot use: only B, to close them
    NSArray<NSString *> *closeOnly = @[@"UIDocumentPickerViewController", @"PHPickerViewController",
        @"UIActivityViewController", @"SFSafariViewController", @"QLPreviewController"];
    for (NSString *name in closeOnly) {
        Class cls = NSClassFromString(name);
        if (cls && [top isKindOfClass:cls]) {
            [self note:@"  -> a screen only B closes"];
            if (button == CNB) [top.presentingViewController dismissViewControllerAnimated:YES completion:nil];
            return;
        }
    }
    Class customControls = NSClassFromString(@"CustomControlsViewController");
    if (customControls && ([top isKindOfClass:customControls] ||
        ([top isKindOfClass:UINavigationController.class] && [((UINavigationController *)top).topViewController isKindOfClass:customControls]))) {
        // The control layout editor is made for touch; B leaves it (it asks whether to save)
        if (button == CNB) {
            UIViewController *editor = [top isKindOfClass:customControls] ? top : ((UINavigationController *)top).topViewController;
            SEL exitSel = NSSelectorFromString(@"actionMenuExit");
            if ([editor respondsToSelector:exitSel]) ((void (*)(id, SEL))objc_msgSend)(editor, exitSel);
        }
        return;
    }

    // Buttons that work everywhere in the launcher
    if (top == split) {
        if (button == CNLB || button == CNRB) {
            [self switchPage:button == CNRB ? 1 : -1 split:split];
            return;
        }
        if (button == CNMenu) {
            LauncherNavigationController *nav = (LauncherNavigationController *)[self detailNavIn:split];
            if ([nav respondsToSelector:@selector(playFromHome)]) [nav playFromHome];
            return;
        }
        if (button == CNOptions) {
            [self showProfileMenuIn:split];
            return;
        }
    }

    // The sidebar slid in over the page (portrait): the controller moves in the sidebar, not under it
    BOOL sidebarShown = top == split && [self sidebarVisibleIn:split];
    if (sidebarShown && !self.sidebarWasVisible && !self.sidebarFocused &&
        split.displayMode == UISplitViewControllerDisplayModeOneOverSecondary) {
        [self note:@"  sidebar slid in over the page: focus goes there"];
        [self focusSidebarIn:split];
    }
    self.sidebarWasVisible = sidebarShown;
    UIViewController *screen = [self screenFor:top split:split];
    // Never drive a sidebar that cannot be seen (that pressed "Send logs" or "Custom controls" by accident)
    if (self.sidebarFocused && (top != split || ![self sidebarVisibleIn:split])) [self focusContent];

    WKWebView *web = (WKWebView *)CNFindView(screen.view, ^BOOL(UIView *v) { return [v isKindOfClass:WKWebView.class]; });
    if (web && !(self.sidebarFocused && top == split)) {
        [self note:@"  -> web page"];
        [self hideRing];
        [self web:web press:button screen:screen top:top split:split];
        return;
    }

    UITableView *table = [screen isKindOfClass:UITableViewController.class] ? ((UITableViewController *)screen).tableView :
        (UITableView *)CNFindView(screen.view, ^BOOL(UIView *v) { return [v isKindOfClass:UITableView.class]; });
    if (table && [table numberOfSections] > 0) {
        [self note:[NSString stringWithFormat:@"  -> list (%@)", self.table == table ? @"same" : @"new"]];
        [self table:table press:button screen:screen top:top split:split showOnly:wasHidden];
        return;
    }

    [self note:@"  -> buttons on the screen"];
    [self controlsIn:screen press:button top:top split:split showOnly:wasHidden];
}

#pragma mark Lists

- (NSIndexPath *)firstVisibleRowIn:(UITableView *)table {
    NSArray<NSIndexPath *> *visible = [table.indexPathsForVisibleRows sortedArrayUsingSelector:@selector(compare:)];
    CGFloat top = table.contentOffset.y + table.adjustedContentInset.top;
    for (NSIndexPath *path in visible) {
        if (CGRectGetMaxY([table rectForRowAtIndexPath:path]) > top + 8) return path;
    }
    if (visible.firstObject) return visible.firstObject;
    for (NSInteger s = 0; s < table.numberOfSections; s++) {
        if ([table numberOfRowsInSection:s] > 0) return [NSIndexPath indexPathForRow:0 inSection:s];
    }
    return nil;
}

- (BOOL)isValidRow:(NSIndexPath *)path in:(UITableView *)table {
    return path && path.section < table.numberOfSections && path.row < [table numberOfRowsInSection:path.section];
}

- (NSIndexPath *)row:(NSIndexPath *)path movedBy:(NSInteger)delta in:(UITableView *)table {
    NSInteger section = path.section, row = path.row;
    NSIndexPath *result = path;
    for (NSInteger n = 0; n < labs(delta); n++) {
        NSInteger s = section, r = row + (delta > 0 ? 1 : -1);
        while (s >= 0 && s < table.numberOfSections && (r < 0 || r >= [table numberOfRowsInSection:s])) {
            if (delta > 0) { s++; r = 0; }
            else { s--; r = s >= 0 ? [table numberOfRowsInSection:s] - 1 : -1; }
        }
        if (s < 0 || s >= table.numberOfSections) break;
        section = s; row = r;
        result = [NSIndexPath indexPathForRow:r inSection:s];
    }
    return result;
}

- (void)focusRow:(NSIndexPath *)path in:(UITableView *)table {
    self.table = table;
    self.row = path;
    self.control = nil;
    if (path) [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionNone animated:YES];
    self.ringShown = YES;
}

- (void)table:(UITableView *)table press:(CNButton)button screen:(UIViewController *)screen top:(UIViewController *)top split:(LauncherSplitViewController *)split showOnly:(BOOL)showOnly {
    if (self.table != table || ![self isValidRow:self.row in:table]) {
        [self focusRow:[self firstVisibleRowIn:table] in:table];
        if (button <= CNA) return;   // the first press only shows where the focus is
    } else if (showOnly && button <= CNRight) {
        [self note:[NSString stringWithFormat:@"  focus box shown again at row %ld.%ld (not moved)", (long)self.row.section, (long)self.row.row]];
        [self focusRow:self.row in:table];
        return;
    }
    NSIndexPath *path = self.row;
    PLPrefTableViewController *pref = [screen isKindOfClass:PLPrefTableViewController.class] ? (PLPrefTableViewController *)screen : nil;

    switch (button) {
        case CNUp: case CNDown: {
            NSIndexPath *next = [self row:path movedBy:button == CNDown ? 1 : -1 in:table];
            [self note:[NSString stringWithFormat:@"  row %ld.%ld -> %ld.%ld of %ld section(s)", (long)path.section, (long)path.row,
                (long)next.section, (long)next.row, (long)table.numberOfSections]];
            [self focusRow:next in:table];
            break;
        }
        case CNLT: case CNRT:
            [self focusRow:[self row:path movedBy:button == CNRT ? 8 : -8 in:table] in:table];
            break;
        case CNLeft: case CNRight: {
            if (pref && [pref crystallControllerAdjustRowAtIndexPath:path by:button == CNRight ? 1 : -1]) break;
            if (top != split) break;
            if (button == CNLeft && !self.sidebarFocused && [self sidebarVisibleIn:split]) {
                [self focusSidebarIn:split];
            } else if (button == CNRight && self.sidebarFocused) {
                [self focusContent];
            }
            break;
        }
        case CNA:
            [self activateRow:path in:table screen:screen split:split top:top];
            break;
        case CNB:
            [self goBackFrom:top split:split];
            break;
        case CNX:
            [self showScreenButtonsOf:screen];
            break;
        case CNY:
            [self showRowOptions:path in:table screen:screen];
            break;
        default:
            break;
    }
}

- (void)activateRow:(NSIndexPath *)path in:(UITableView *)table screen:(UIViewController *)screen split:(LauncherSplitViewController *)split top:(UIViewController *)top {
    if ([screen isKindOfClass:PLPrefTableViewController.class] &&
        [(PLPrefTableViewController *)screen crystallControllerActivateRowAtIndexPath:path]) {
        return;
    }
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    if (cell && !cell.userInteractionEnabled) return;
    UIView *accessory = cell.accessoryView;
    if ([accessory isKindOfClass:UISwitch.class]) {
        UISwitch *toggle = (UISwitch *)accessory;
        if (!toggle.enabled) return;
        [toggle setOn:!toggle.isOn animated:YES];
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        return;
    }
    if ([accessory isKindOfClass:UITextField.class]) {
        [accessory becomeFirstResponder];
        return;
    }
    UIButton *menuButton = (UIButton *)CNFindView(cell.contentView, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIButton.class] && ((UIButton *)v).menu && ((UIButton *)v).showsMenuAsPrimaryAction;
    });
    if (menuButton) {
        [self presentMenu:menuButton.menu from:screen anchor:menuButton];
        return;
    }

    id<UITableViewDelegate> delegate = table.delegate;
    NSIndexPath *target = path;
    if ([delegate respondsToSelector:@selector(tableView:willSelectRowAtIndexPath:)]) {
        target = [delegate tableView:table willSelectRowAtIndexPath:path];
        if (!target) return;
    }
    [table selectRowAtIndexPath:target animated:NO scrollPosition:UITableViewScrollPositionNone];
    if ([delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
        [delegate tableView:table didSelectRowAtIndexPath:target];
    }
    // Choosing a page in the sidebar moves on to that page
    if (self.sidebarFocused && top == split && target.row < CNPageCount(delegate)) {
        [self focusContent];
    }
}

// Y: what a long press or a swipe would offer for this row
- (void)showRowOptions:(NSIndexPath *)path in:(UITableView *)table screen:(UIViewController *)screen {
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    if (!cell) return;
    NSString *name = [cell.textLabel.text copy];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    id<UITableViewDelegate> delegate = table.delegate;

    if ([delegate respondsToSelector:@selector(tableView:contextMenuConfigurationForRowAtIndexPath:point:)]) {
        UIContextMenuConfiguration *config = [delegate tableView:table contextMenuConfigurationForRowAtIndexPath:path point:CGPointZero];
        UIMenu *menu = nil;
        @try {
            UIMenu *(^provider)(NSArray *) = [config valueForKey:@"actionProvider"];
            if (provider) menu = provider(@[]);
        } @catch (NSException *e) {}
        if (menu) [self addMenu:menu to:sheet from:screen anchor:cell];
    }
    NSMutableArray<UIContextualAction *> *swipes = [NSMutableArray new];
    if ([delegate respondsToSelector:@selector(tableView:leadingSwipeActionsConfigurationForRowAtIndexPath:)]) {
        [swipes addObjectsFromArray:[delegate tableView:table leadingSwipeActionsConfigurationForRowAtIndexPath:path].actions ?: @[]];
    }
    if ([delegate respondsToSelector:@selector(tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:)]) {
        [swipes addObjectsFromArray:[delegate tableView:table trailingSwipeActionsConfigurationForRowAtIndexPath:path].actions ?: @[]];
    }
    for (UIContextualAction *swipe in swipes) {
        if (!swipe.title.length) continue;
        [sheet addAction:[UIAlertAction actionWithTitle:swipe.title
            style:swipe.style == UIContextualActionStyleDestructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                if (swipe.handler) swipe.handler(swipe, cell, ^(BOOL done) {});
            }]];
    }
    // Plain swipe to delete
    id<UITableViewDataSource> source = table.dataSource;
    if (swipes.count == 0 && [source respondsToSelector:@selector(tableView:commitEditingStyle:forRowAtIndexPath:)]) {
        BOOL canEdit = ![source respondsToSelector:@selector(tableView:canEditRowAtIndexPath:)] || [source tableView:table canEditRowAtIndexPath:path];
        UITableViewCellEditingStyle style = UITableViewCellEditingStyleDelete;
        if ([delegate respondsToSelector:@selector(tableView:editingStyleForRowAtIndexPath:)]) {
            style = [delegate tableView:table editingStyleForRowAtIndexPath:path];
        }
        if (canEdit && style == UITableViewCellEditingStyleDelete) {
            [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Delete", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                // The list may have changed while the menu was open: only delete what the menu was opened for
                NSString *now = [self isValidRow:path in:table] ? [table cellForRowAtIndexPath:path].textLabel.text : nil;
                if (now != name && ![now isEqualToString:name]) return;
                if (![self isValidRow:path in:table]) return;
                [source tableView:table commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:path];
            }]];
        }
    }
    if (sheet.actions.count == 0) return;
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:sheet from:screen anchor:cell];
}

#pragma mark Sidebar

- (void)focusSidebarIn:(LauncherSplitViewController *)split {
    UINavigationController *sidebar = [self sidebarNavIn:split];
    // Only a sidebar that is already on screen; LB and RB switch pages without it
    if (!sidebar || ![self sidebarVisibleIn:split]) return;
    self.sidebarFocused = YES;
    UITableView *table = ((UITableViewController *)sidebar.topViewController).tableView;
    if ([table isKindOfClass:UITableView.class]) {
        NSIndexPath *selected = table.indexPathForSelectedRow;
        [self focusRow:[self isValidRow:selected in:table] ? selected : [self firstVisibleRowIn:table] in:table];
    }
}

- (void)focusContent {
    self.sidebarFocused = NO;
    self.table = nil;
    self.row = nil;
    self.control = nil;
}

- (void)switchPage:(NSInteger)step split:(LauncherSplitViewController *)split {
    UINavigationController *sidebar = [self sidebarNavIn:split] ?: [self detailNavIn:split];
    UITableViewController *menu = (UITableViewController *)sidebar.viewControllers.firstObject;
    if (![menu isKindOfClass:UITableViewController.class]) return;
    UITableView *table = menu.tableView;
    NSInteger pages = MIN(CNPageCount(menu), [table numberOfRowsInSection:0]);
    if (pages <= 0) return;
    NSInteger current = table.indexPathForSelectedRow.row;
    if (!table.indexPathForSelectedRow || current >= pages) current = 0;
    NSIndexPath *next = [NSIndexPath indexPathForRow:(current + step + pages) % pages inSection:0];
    [table selectRowAtIndexPath:next animated:NO scrollPosition:UITableViewScrollPositionNone];
    [menu tableView:table didSelectRowAtIndexPath:next];
    [self focusContent];
}

#pragma mark Web pages (Home, Mods & more)

- (void)web:(WKWebView *)web press:(CNButton)button screen:(UIViewController *)screen top:(UIViewController *)top split:(LauncherSplitViewController *)split {
    if (button == CNLT || button == CNRT) {
        [self scrollBy:(button == CNRT ? 1 : -1) * web.bounds.size.height * 0.8 top:top split:split];
        return;
    }
    if (button > CNY) return;
    NSString *script = [NSString stringWithFormat:@"(function(b){var p=(window.Crystall&&window.Crystall.pad)||(window.CrystallBrowse&&window.CrystallBrowse.pad);var r=p?p(b):false;return typeof r==='string'?r:!!r;})('%@')", CNNames[button]];
    __weak CrystallControllerNav *weakSelf = self;
    __weak UIViewController *weakScreen = screen, *weakTop = top;
    __weak WKWebView *weakWeb = web;
    __weak LauncherSplitViewController *weakSplit = split;
    [web evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if ([result isKindOfClass:NSString.class]) {
            if ([result hasPrefix:@"type:"]) [weakSelf typeIntoWeb:weakWeb text:[result substringFromIndex:5] window:weakWeb.window];
            return;
        }
        if ([result respondsToSelector:@selector(boolValue)] && [result boolValue]) return;
        CrystallControllerNav *nav = weakSelf;
        if (!nav || !weakTop || !weakSplit) return;
        if (button == CNLeft && weakTop == weakSplit && [nav sidebarVisibleIn:weakSplit]) {
            [nav focusSidebarIn:weakSplit];
        } else if (button == CNB) {
            [nav goBackFrom:weakTop split:weakSplit];
        } else if (button == CNX && weakScreen) {
            [nav showScreenButtonsOf:weakScreen];
        }
    }];
}

- (void)scrollBy:(CGFloat)dy top:(UIViewController *)top split:(LauncherSplitViewController *)split {
    UIViewController *screen = [self screenFor:top split:split];
    WKWebView *web = (WKWebView *)CNFindView(screen.view, ^BOOL(UIView *v) { return [v isKindOfClass:WKWebView.class]; });
    if (web) {
        // The Mods & more detail view scrolls by itself, everything else scrolls the page
        NSString *script = [NSString stringWithFormat:@"(function(dy){var d=document.getElementById('detail');if(d&&!d.hidden){d.scrollBy(0,dy);}else{window.scrollBy(0,dy);}})(%f)", dy];
        [web evaluateJavaScript:script completionHandler:nil];
        return;
    }
    UIScrollView *scroll = [screen isKindOfClass:UITableViewController.class] ? ((UITableViewController *)screen).tableView :
        (UIScrollView *)CNFindView(screen.view, ^BOOL(UIView *v) { return [v isKindOfClass:UIScrollView.class] && ((UIScrollView *)v).scrollEnabled; });
    if (!scroll) return;
    CGFloat minY = -scroll.adjustedContentInset.top;
    CGFloat maxY = MAX(minY, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.size.height);
    scroll.contentOffset = CGPointMake(scroll.contentOffset.x, MIN(maxY, MAX(minY, scroll.contentOffset.y + dy)));
}

#pragma mark Screens made of plain controls

- (NSArray<UIControl *> *)controlsIn:(UIView *)root {
    NSMutableArray<UIControl *> *out = [NSMutableArray new];
    CGRect screen = root.window.bounds;
    void (^__block walk)(UIView *);
    void (^walkRef)(UIView *);
    walkRef = walk = ^(UIView *view) {
        if (view.hidden || view.alpha < 0.01 || !view.userInteractionEnabled) return;
        if ([view isKindOfClass:UIControl.class]) {
            UIControl *control = (UIControl *)view;
            CGRect rect = [view convertRect:view.bounds toView:nil];
            if (control.enabled && rect.size.width > 4 && rect.size.height > 4 && CGRectIntersectsRect(rect, screen)) {
                [out addObject:control];
            }
            return;
        }
        for (UIView *sub in view.subviews) walk(sub);
    };
    walkRef(root);
    walk = nil;
    return out;
}

- (void)controlsIn:(UIViewController *)screen press:(CNButton)button top:(UIViewController *)top split:(LauncherSplitViewController *)split showOnly:(BOOL)showOnly {
    NSArray<UIControl *> *controls = [self controlsIn:screen.view];
    UIControl *focused = [controls containsObject:(UIControl *)self.control] ? (UIControl *)self.control : nil;
    self.table = nil;
    if (!focused) {
        if (button == CNB) { [self goBackFrom:top split:split]; return; }
        if (button == CNX) { [self showScreenButtonsOf:screen]; return; }
        self.control = controls.firstObject;
        self.ringShown = YES;
        return;
    }
    if (showOnly && button <= CNRight) { self.ringShown = YES; return; }

    switch (button) {
        case CNUp: case CNDown: case CNLeft: case CNRight: {
            if ((button == CNLeft || button == CNRight) && [self adjust:focused by:button == CNRight ? 1 : -1]) break;
            CGRect a = [focused convertRect:focused.bounds toView:nil];
            UIControl *best = nil;
            CGFloat bestScore = CGFLOAT_MAX;
            for (UIControl *other in controls) {
                if (other == focused) continue;
                CGRect b = [other convertRect:other.bounds toView:nil];
                CGFloat main, sideGap;
                if (button == CNRight) { if (CGRectGetMinX(b) < CGRectGetMaxX(a) - 2) continue; main = CGRectGetMinX(b) - CGRectGetMaxX(a); sideGap = MAX(0, MAX(CGRectGetMinY(b) - CGRectGetMaxY(a), CGRectGetMinY(a) - CGRectGetMaxY(b))); }
                else if (button == CNLeft) { if (CGRectGetMaxX(b) > CGRectGetMinX(a) + 2) continue; main = CGRectGetMinX(a) - CGRectGetMaxX(b); sideGap = MAX(0, MAX(CGRectGetMinY(b) - CGRectGetMaxY(a), CGRectGetMinY(a) - CGRectGetMaxY(b))); }
                else if (button == CNDown) { if (CGRectGetMinY(b) < CGRectGetMaxY(a) - 2) continue; main = CGRectGetMinY(b) - CGRectGetMaxY(a); sideGap = MAX(0, MAX(CGRectGetMinX(b) - CGRectGetMaxX(a), CGRectGetMinX(a) - CGRectGetMaxX(b))); }
                else { if (CGRectGetMaxY(b) > CGRectGetMinY(a) + 2) continue; main = CGRectGetMinY(a) - CGRectGetMaxY(b); sideGap = MAX(0, MAX(CGRectGetMinX(b) - CGRectGetMaxX(a), CGRectGetMinX(a) - CGRectGetMaxX(b))); }
                CGFloat score = main + sideGap * 3 + (sideGap > 0 ? 400 : 0);
                if (score < bestScore) { bestScore = score; best = other; }
            }
            if (best) {
                self.control = best;
            } else if (button == CNLeft && top == split && [self sidebarVisibleIn:split]) {
                [self focusSidebarIn:split];
            }
            break;
        }
        case CNA:
            [self activateControl:focused screen:screen];
            break;
        case CNB:
            [self goBackFrom:top split:split];
            break;
        case CNX:
            [self showScreenButtonsOf:screen];
            break;
        default:
            break;
    }
}

- (BOOL)adjust:(UIControl *)control by:(NSInteger)step {
    if ([control isKindOfClass:UISlider.class]) {
        UISlider *slider = (UISlider *)control;
        float range = slider.maximumValue - slider.minimumValue;
        // Whole steps, except where the whole slider is only a few wide (0 to 1)
        float increment = range <= 10 ? range / 50 : MAX(1, roundf(range / 50));
        slider.value = MIN(slider.maximumValue, MAX(slider.minimumValue, slider.value + step * increment));
        [slider sendActionsForControlEvents:UIControlEventValueChanged];
        return YES;
    }
    if ([control isKindOfClass:UISegmentedControl.class]) {
        UISegmentedControl *segments = (UISegmentedControl *)control;
        NSInteger next = segments.selectedSegmentIndex + step;
        if (next >= 0 && next < segments.numberOfSegments) {
            segments.selectedSegmentIndex = next;
            [segments sendActionsForControlEvents:UIControlEventValueChanged];
        }
        return YES;
    }
    if ([control isKindOfClass:UIStepper.class]) {
        UIStepper *stepper = (UIStepper *)control;
        stepper.value = MIN(stepper.maximumValue, MAX(stepper.minimumValue, stepper.value + step * stepper.stepValue));
        [stepper sendActionsForControlEvents:UIControlEventValueChanged];
        return YES;
    }
    return NO;
}

- (void)activateControl:(UIControl *)control screen:(UIViewController *)screen {
    if ([control isKindOfClass:UISwitch.class]) {
        UISwitch *toggle = (UISwitch *)control;
        [toggle setOn:!toggle.isOn animated:YES];
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([control isKindOfClass:UITextField.class]) {
        [control becomeFirstResponder];
    } else if ([control isKindOfClass:UISegmentedControl.class]) {
        UISegmentedControl *segments = (UISegmentedControl *)control;
        if (segments.numberOfSegments == 0) return;
        segments.selectedSegmentIndex = (segments.selectedSegmentIndex + 1) % segments.numberOfSegments;
        [segments sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([control isKindOfClass:UIButton.class] && ((UIButton *)control).menu && ((UIButton *)control).showsMenuAsPrimaryAction) {
        [self presentMenu:((UIButton *)control).menu from:screen anchor:control];
    } else if (![control isKindOfClass:UISlider.class]) {
        [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered | UIControlEventTouchUpInside];
    }
}

#pragma mark Alerts and action sheets

- (NSArray *)alertItems:(UIAlertController *)alert {
    NSMutableArray *items = [NSMutableArray new];
    [items addObjectsFromArray:alert.textFields ?: @[]];
    for (UIAlertAction *action in alert.actions) {
        if (action.enabled) [items addObject:action];
    }
    return items;
}

- (void)alert:(UIAlertController *)alert press:(CNButton)button {
    NSArray *items = [self alertItems:alert];
    if (items.count == 0) return;
    if (self.alert != alert) {
        self.alert = alert;
        NSUInteger start = alert.preferredAction ? [items indexOfObject:alert.preferredAction] : NSNotFound;
        if (start == NSNotFound) {
            start = 0;
            for (NSUInteger i = 0; i < items.count; i++) {
                if ([items[i] isKindOfClass:UIAlertAction.class] && ((UIAlertAction *)items[i]).style != UIAlertActionStyleCancel) { start = i; break; }
            }
        }
        self.alertIndex = start;
        self.ringShown = YES;
        if (button != CNB) return;   // the first press shows where the focus is
    }
    self.alertIndex = MIN(MAX(0, self.alertIndex), (NSInteger)items.count - 1);
    self.ringShown = YES;

    switch (button) {
        case CNUp: case CNLeft:
            self.alertIndex = MAX(0, self.alertIndex - 1);
            break;
        case CNDown: case CNRight:
            self.alertIndex = MIN((NSInteger)items.count - 1, self.alertIndex + 1);
            break;
        case CNA: {
            id item = items[self.alertIndex];
            if ([item isKindOfClass:UITextField.class]) {
                [item becomeFirstResponder];
            } else {
                [self trigger:item in:alert];
            }
            break;
        }
        case CNB: {
            UIAlertAction *cancel = nil;
            for (UIAlertAction *action in alert.actions) {
                if (action.style == UIAlertActionStyleCancel) cancel = action;
            }
            if (!cancel && alert.actions.count == 1) cancel = alert.actions.firstObject;
            if (cancel) {
                [self trigger:cancel in:alert];
            } else if (alert.preferredStyle == UIAlertControllerStyleActionSheet) {
                [alert.presentingViewController dismissViewControllerAnimated:YES completion:nil];
            }
            break;
        }
        default:
            break;
    }
}

- (void)trigger:(UIAlertAction *)action in:(UIAlertController *)alert {
    self.alert = nil;
    SEL dismiss = NSSelectorFromString(@"_dismissAnimated:triggeringAction:");
    if ([alert respondsToSelector:dismiss]) {
        ((void (*)(id, SEL, BOOL, id))objc_msgSend)(alert, dismiss, YES, action);
        return;
    }
    void (^handler)(UIAlertAction *) = nil;
    @try { handler = [action valueForKey:@"handler"]; } @catch (NSException *e) {}
    [alert.presentingViewController dismissViewControllerAnimated:YES completion:^{
        if (handler) handler(action);
    }];
}

// Where the focused alert entry is: its title label, widened to the whole row
- (CGRect)alertRect:(UIAlertController *)alert inView:(UIView *)target {
    NSArray *items = [self alertItems:alert];
    if (self.alertIndex >= (NSInteger)items.count) return CGRectNull;
    id item = items[self.alertIndex];
    UIView *view = nil;
    if ([item isKindOfClass:UITextField.class]) {
        view = item;
        return CGRectInset([view convertRect:view.bounds toView:target], -6, -6);
    }
    NSString *title = ((UIAlertAction *)item).title;
    UIView *label = CNFindView(alert.view, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqualToString:title];
    });
    if (!label) return CGRectNull;
    UIView *row = label;
    for (UIView *v = label.superview; v && v != alert.view; v = v.superview) {
        if (v.bounds.size.height > label.bounds.size.height + 40) break;
        row = v;
    }
    CGRect rect = [row convertRect:row.bounds toView:target];
    if (row == label) rect = CGRectInset(rect, -16, -10);
    return CGRectInset(rect, 3, 3);
}

#pragma mark Picker wheels

- (void)picker:(UIPickerView *)picker of:(UIResponder *)field press:(CNButton)button {
    [self hideRing];
    if (button == CNUp || button == CNDown) {
        if (picker.numberOfComponents == 0) return;
        NSInteger count = [picker numberOfRowsInComponent:0];
        NSInteger row = [picker selectedRowInComponent:0] + (button == CNDown ? 1 : -1);
        if (row < 0 || row >= count) return;
        [picker selectRow:row inComponent:0 animated:YES];
        if ([picker.delegate respondsToSelector:@selector(pickerView:didSelectRow:inComponent:)]) {
            [picker.delegate pickerView:picker didSelectRow:row inComponent:0];
        }
    } else if (button == CNA || button == CNB) {
        // The Done button above the wheel, if there is one, so the choice is applied as with touch
        UIToolbar *bar = [field.inputAccessoryView isKindOfClass:UIToolbar.class] ? (UIToolbar *)field.inputAccessoryView : nil;
        for (UIBarButtonItem *item in bar.items.reverseObjectEnumerator) {
            if (item.action) {
                [UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil];
                return;
            }
        }
        [field resignFirstResponder];
    }
}

#pragma mark Menus as action sheets

- (void)addMenu:(UIMenu *)menu to:(UIAlertController *)sheet from:(UIViewController *)presenter anchor:(UIView *)anchor {
    for (UIMenuElement *element in menu.children) {
        if ([element isKindOfClass:UIMenu.class]) {
            UIMenu *sub = (UIMenu *)element;
            if ((sub.options & UIMenuOptionsDisplayInline) || sub.title.length == 0) {
                [self addMenu:sub to:sheet from:presenter anchor:anchor];
            } else {
                __weak CrystallControllerNav *weakSelf = self;
                [sheet addAction:[UIAlertAction actionWithTitle:[sub.title stringByAppendingString:@" …"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [weakSelf presentMenu:sub from:presenter anchor:anchor];
                    });
                }]];
            }
        } else if ([element isKindOfClass:UIAction.class]) {
            UIAction *item = (UIAction *)element;
            if (item.attributes & UIMenuElementAttributesDisabled) continue;
            if (@available(iOS 16.0, *)) {
                if (item.attributes & UIMenuElementAttributesHidden) continue;
            }
            NSString *title = item.state == UIMenuElementStateOn ? [NSString stringWithFormat:@"✓ %@", item.title] : item.title;
            [sheet addAction:[UIAlertAction actionWithTitle:title
                style:(item.attributes & UIMenuElementAttributesDestructive) ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
                    CNPerformMenuAction(item, anchor);
                }]];
        }
    }
}

- (void)presentMenu:(UIMenu *)menu from:(UIViewController *)presenter anchor:(UIView *)anchor {
    if (!menu || !presenter) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:menu.title.length ? menu.title : nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [self addMenu:menu to:sheet from:presenter anchor:anchor];
    if (sheet.actions.count == 0) return;
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:sheet from:presenter anchor:anchor];
}

- (void)present:(UIAlertController *)sheet from:(UIViewController *)presenter anchor:(UIView *)anchor {
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    UIView *source = anchor.window ? anchor : presenter.view;
    sheet.popoverPresentationController.sourceView = source;
    sheet.popoverPresentationController.sourceRect = anchor.window ? anchor.bounds :
        CGRectMake(CGRectGetMidX(source.bounds), CGRectGetMidY(source.bounds), 1, 1);
    [presenter presentViewController:sheet animated:YES completion:nil];
}

// X: the buttons in this screen's title bar (+, Done, Help, ...)
- (void)showScreenButtonsOf:(UIViewController *)screen {
    UINavigationItem *navItem = screen.navigationItem;
    NSMutableArray<UIBarButtonItem *> *items = [NSMutableArray new];
    [items addObjectsFromArray:navItem.leftBarButtonItems ?: @[]];
    [items addObjectsFromArray:navItem.rightBarButtonItems ?: @[]];
    UIBarButtonItem *sidebarToggle = screen.splitViewController.displayModeButtonItem;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:screen.title ?: navItem.title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak CrystallControllerNav *weakSelf = self;
    for (UIBarButtonItem *item in items) {
        if (item == sidebarToggle || !item.enabled) continue;
        if (@available(iOS 16.0, *)) {
            if (item.hidden) continue;
        }
        __weak UIViewController *weakScreen = screen;
        [sheet addAction:[UIAlertAction actionWithTitle:CNBarItemName(item) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf triggerBarItem:item screen:weakScreen];
            });
        }]];
    }
    if (sheet.actions.count == 0) return;
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:sheet from:screen anchor:nil];
}

- (BOOL)triggerBarItem:(UIBarButtonItem *)item screen:(UIViewController *)screen {
    if (!item || !item.enabled) return NO;
    if (@available(iOS 14.0, *)) {
        if (item.primaryAction) {
            CNPerformMenuAction(item.primaryAction, item);
            return YES;
        }
    }
    if (item.menu && !item.action) {
        [self presentMenu:item.menu from:screen anchor:nil];
        return YES;
    }
    if (item.action) {
        [UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil];
        return YES;
    }
    UIControl *control = (UIControl *)CNFindView(item.customView, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; });
    if (control) {
        if ([control isKindOfClass:UIButton.class] && ((UIButton *)control).menu && ((UIButton *)control).showsMenuAsPrimaryAction) {
            [self presentMenu:((UIButton *)control).menu from:screen anchor:control];
        } else {
            [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered | UIControlEventTouchUpInside];
        }
        return YES;
    }
    return NO;
}

// Options button: switch the profile, like the profile button in the bottom bar
- (void)showProfileMenuIn:(LauncherSplitViewController *)split {
    UINavigationController *nav = [self detailNavIn:split];
    UIButton *button = nil;
    @try { button = [nav valueForKey:@"profileMenuButton"]; } @catch (NSException *e) {}
    if (![button isKindOfClass:UIButton.class] || !button.enabled || !button.menu) return;
    [self presentMenu:button.menu from:nav.topViewController anchor:button];
}

#pragma mark Back

- (void)goBackFrom:(UIViewController *)top split:(LauncherSplitViewController *)split {
    if (top != split) {
        UINavigationController *nav = [top isKindOfClass:UINavigationController.class] ? (UINavigationController *)top : top.navigationController;
        if (nav.viewControllers.count > 1) {
            [nav popViewControllerAnimated:YES];
            [self focusContent];
            return;
        }
        UIViewController *screen = nav.topViewController ?: top;
        if (top.isModalInPresentation || screen.isModalInPresentation) {
            // Pages that must be closed with their own button (they save or cancel something)
            UINavigationItem *item = screen.navigationItem;
            if ([self triggerBarItem:item.leftBarButtonItems.firstObject ?: item.leftBarButtonItem screen:screen] ||
                [self triggerBarItem:item.rightBarButtonItems.firstObject ?: item.rightBarButtonItem screen:screen]) {
                [self focusContent];
                return;
            }
        }
        [top.presentingViewController dismissViewControllerAnimated:YES completion:nil];
        [self focusContent];
        return;
    }
    if (self.sidebarFocused) {
        [self focusContent];
        return;
    }
    UINavigationController *detail = [self detailNavIn:split];
    if (detail.viewControllers.count > 1) {
        [detail popViewControllerAnimated:YES];
        [self focusContent];
    }
}

#pragma mark Typing with the controller

// A text field got the focus through the controller: type into it with the controller
// keyboard instead of the iPad keyboard, which a controller cannot use
- (void)typeInto:(UIResponder<UIKeyInput> *)field window:(UIWindow *)window {
    if (!window || CrystallPadKeyboard.current) return;
    UITextField *textField = [field isKindOfClass:UITextField.class] ? (UITextField *)field : nil;
    UITextView *textView = [field isKindOfClass:UITextView.class] ? (UITextView *)field : nil;
    if (!textField && !textView) return;
    // An empty input view keeps the iPad keyboard away while this one is open
    BOOL restore = NO;
    if (textField && !textField.inputView) { textField.inputView = [UIView new]; restore = YES; }
    if (textView && !textView.inputView) { textView.inputView = [UIView new]; restore = YES; }
    if (restore) [field reloadInputViews];
    [self hideRing];
    [self note:[NSString stringWithFormat:@"  controller keyboard opened for a text field (%@)", textField.placeholder ?: NSStringFromClass(field.class)]];

    CrystallPadKeyboard *keyboard = [CrystallPadKeyboard showIn:window];
    __weak CrystallPadKeyboard *weakKeyboard = keyboard;
    __weak UIResponder<UIKeyInput> *weakField = field;
    keyboard.placeholder = textField.placeholder;
    keyboard.insert = ^(NSString *text) { [weakField insertText:text]; };
    keyboard.backspace = ^{ [weakField deleteBackward]; };
    keyboard.currentText = ^NSString *{
        UIResponder *f = weakField;
        if ([f isKindOfClass:UITextField.class]) {
            UITextField *t = (UITextField *)f;
            return t.isSecureTextEntry ? [@"" stringByPaddingToLength:t.text.length withString:@"•" startingAtIndex:0] : t.text;
        }
        return [f isKindOfClass:UITextView.class] ? ((UITextView *)f).text : @"";
    };
    keyboard.enter = ^{
        UIResponder *f = weakField;
        if ([f isKindOfClass:UITextView.class]) {
            [(UITextView *)f insertText:@"\n"];
            return;
        }
        UITextField *t = (UITextField *)f;
        if ([t.delegate respondsToSelector:@selector(textFieldShouldReturn:)]) {
            [t.delegate textFieldShouldReturn:t];
        }
        [t sendActionsForControlEvents:UIControlEventEditingDidEndOnExit];
        [weakKeyboard dismiss];
    };
    __weak CrystallControllerNav *weakNav = self;
    keyboard.closed = ^{
        UIResponder *f = weakField;
        weakNav.closedField = f;
        weakNav.closedFieldAt = CACurrentMediaTime();
        [weakNav note:@"  controller keyboard closed"];
        if (restore) {
            if ([f isKindOfClass:UITextField.class]) ((UITextField *)f).inputView = nil;
            if ([f isKindOfClass:UITextView.class]) ((UITextView *)f).inputView = nil;
        }
        if (f.isFirstResponder) [f resignFirstResponder];
    };
    [keyboard refreshText];
}

// The same for a text box in a web page (the Mods & more search)
- (void)typeIntoWeb:(WKWebView *)web text:(NSString *)start window:(UIWindow *)window {
    if (!window || CrystallPadKeyboard.current) return;
    [self hideRing];
    NSMutableString *text = start.mutableCopy ?: [NSMutableString new];
    __weak WKWebView *weakWeb = web;
    void (^send)(BOOL) = ^(BOOL enter) {
        NSData *json = [NSJSONSerialization dataWithJSONObject:@[text.copy, @(enter)] options:0 error:nil];
        if (!json) return;
        NSString *args = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
        [weakWeb evaluateJavaScript:[NSString stringWithFormat:@"window.CrystallBrowse&&CrystallBrowse.padText.apply(null,%@)", args] completionHandler:nil];
    };
    CrystallPadKeyboard *keyboard = [CrystallPadKeyboard showIn:window];
    __weak CrystallPadKeyboard *weakKeyboard = keyboard;
    keyboard.placeholder = localize(@"crystall.controller.type_here", nil);
    keyboard.insert = ^(NSString *add) { [text appendString:add]; send(NO); };
    keyboard.backspace = ^{
        if (text.length == 0) return;
        [text deleteCharactersInRange:[text rangeOfComposedCharacterSequenceAtIndex:text.length - 1]];
        send(NO);
    };
    keyboard.enter = ^{ send(YES); [weakKeyboard dismiss]; };
    keyboard.currentText = ^NSString *{ return text; };
    [keyboard refreshText];
}

#pragma mark Java window (Execute .jar)

- (void)javaPress:(CNButton)button java:(JavaGUIViewController *)java {
    [self hideRing];
    switch (button) {
        case CNA: [java controllerMouseButton:1 pressed:YES]; break;
        case CNB: [java controllerMouseButton:3 pressed:YES]; break;
        case CNX: [java controllerToggleKeyboard]; break;
        case CNY: [java controllerKey:CNVKTab]; break;
        case CNMenu: [java controllerKey:CNVKEnter]; break;
        case CNOptions: [java controllerKey:CNVKEscape]; break;
        case CNUp: [java controllerKey:CNVKUp]; break;
        case CNDown: [java controllerKey:CNVKDown]; break;
        case CNLeft: [java controllerKey:CNVKLeft]; break;
        case CNRight: [java controllerKey:CNVKRight]; break;
        default: break;
    }
}

- (void)javaRelease:(CNButton)button java:(JavaGUIViewController *)java {
    if (button == CNA) [java controllerMouseButton:1 pressed:NO];
    if (button == CNB) [java controllerMouseButton:3 pressed:NO];
}

#pragma mark The focus ring

- (CrystallFocusRingView *)ringIn:(UIWindow *)window {
    if (!self.ring) {
        // A glowing gradient outline that slowly turns; colours from Settings > General > Focus ring
        CrystallFocusRingView *ring = [[CrystallFocusRingView alloc] initWithFrame:CGRectZero];
        ring.layer.zPosition = 10000;
        self.ring = ring;
    }
    if (self.ring.superview != window) [window addSubview:self.ring];
    return self.ring;
}

- (void)hideRing {
    self.ringShown = NO;
    self.ring.hidden = YES;
}

- (void)updateRingWithTop:(UIViewController *)top split:(LauncherSplitViewController *)split {
    if (!self.ringShown || self.touchedSinceUse || CrystallPadKeyboard.current) {
        self.ring.hidden = YES;
        return;
    }
    CGRect rect = CGRectNull;
    UIWindow *window = nil;
    CGFloat radius = 14;
    if ([top isKindOfClass:UIAlertController.class]) {
        UIAlertController *alert = (UIAlertController *)top;
        window = alert.view.window;
        if (alert == self.alert && window) rect = [self alertRect:alert inView:window];
    } else if (self.table && self.row && [self isValidRow:self.row in:self.table] && CNIsShown(self.table)) {
        window = self.table.window;
        // Only while that list belongs to the screen being driven
        UIViewController *screen = [self screenFor:top split:split];
        if ([self.table isDescendantOfView:screen.view]) {
            rect = [self.table convertRect:[self.table rectForRowAtIndexPath:self.row] toView:window];
            rect = CGRectInset(rect, 0, -1);
        }
    } else if (self.control && CNIsShown(self.control)) {
        window = self.control.window;
        rect = CGRectInset([self.control convertRect:self.control.bounds toView:window], -5, -5);
        radius = self.control.layer.cornerRadius > 0 ? self.control.layer.cornerRadius + 5 : 14;
    }
    if (CGRectIsNull(rect) || !window) {
        if (!self.ringMissingNoted) [self note:@"  focus box cannot be drawn here (nothing focused on this screen)"];
        self.ringMissingNoted = YES;
        self.ring.hidden = YES;
        return;
    }
    self.ringMissingNoted = NO;
    CrystallFocusRingView *ring = [self ringIn:window];
    [window bringSubviewToFront:ring];
    ring.hidden = NO;
    // The ring shows up on the new item with a short, soft fade-in (no sliding, no bounce)
    if (!CGRectEqualToRect(ring.frame, rect)) {
        [UIView performWithoutAnimation:^{
            ring.cornerRadius = MIN(radius, MIN(rect.size.width, rect.size.height) / 2);
            ring.frame = rect;
            [ring layoutIfNeeded];
        }];
        [ring appear];
    }
}

#pragma mark A short help line

- (void)showHint {
    UIWindow *window = self.window;
    if (!window) return;
    CFTimeInterval t = CACurrentMediaTime();
    if (t - self.hintShown < 60) return;
    self.hintShown = t;
    if (!self.hint) {
        UILabel *hint = [UILabel new];
        hint.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        hint.textColor = UIColor.whiteColor;
        hint.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.88];
        hint.textAlignment = NSTextAlignmentCenter;
        hint.numberOfLines = 0;
        hint.layer.cornerRadius = 16;
        hint.layer.masksToBounds = YES;
        hint.userInteractionEnabled = NO;
        hint.layer.zPosition = 10001;
        self.hint = hint;
    }
    UILabel *hint = self.hint;
    hint.text = localize(@"crystall.controller.hint", nil);
    [window addSubview:hint];
    CGFloat width = MIN(window.bounds.size.width - 32, 720);
    CGSize size = [hint sizeThatFits:CGSizeMake(width - 32, CGFLOAT_MAX)];
    hint.frame = CGRectMake((window.bounds.size.width - MIN(width, size.width + 36)) / 2,
        window.safeAreaInsets.top + 10, MIN(width, size.width + 36), size.height + 18);
    hint.alpha = 0;
    [UIView animateWithDuration:0.25 animations:^{ hint.alpha = 1; } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.4 delay:5 options:0 animations:^{ hint.alpha = 0; } completion:^(BOOL done) {
            if (done && hint.alpha < 0.01) [hint removeFromSuperview];
        }];
    }];
}

@end
