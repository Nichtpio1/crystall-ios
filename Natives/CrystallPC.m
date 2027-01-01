#import "CrystallPC.h"
#import <Security/Security.h>
#import <arpa/inet.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <sys/utsname.h>
#import "CrystallBenchmark.h"
#import "CrystallGames.h"
#import "CrystallShortcuts.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "SurfaceViewController.h"
#import "UIKit+hook.h"
#import "input/ControllerInput.h"
#import "environ.h"
#import "glfw_keycodes.h"
#import "pclink/far.h"
#import "pclink/link_stream.h"
#import "utils.h"
#import <stdatomic.h>

extern atomic_uint CrystallPicturesDrawn; // egl_bridge.m
extern atomic_bool CrystallDrawsWithVulkan;
extern void (*_Atomic CrystallShowPixels)(const void *rgba, int width, int height); // osm_bridge.m

void CrystallWantGameSize(int steamID, int width, int height); // CrystallSteamFiles.m

@interface CrystallShortcuts (PC)
+ (NSString *)gameDirForProfile:(NSDictionary *)profile;
+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world;
@end

static void OnMain(void (^block)(void)) {
    if (NSThread.isMainThread) block();
    else dispatch_sync(dispatch_get_main_queue(), block);
}

static NSString *Text(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }

#pragma mark - The PC's keyboard and mouse in Minecraft Java

// The game takes keys as GLFW names them. Letters and digits have the same numbers as in Windows
static int JavaKey(int key) {
    if ((key >= '0' && key <= '9') || (key >= 'A' && key <= 'Z')) return key;
    if (key >= 0x70 && key <= 0x7B) return GLFW_KEY_F1 + key - 0x70;
    if (key >= 0x60 && key <= 0x69) return GLFW_KEY_NUMPAD_0 + key - 0x60;
    switch (key) {
        case 0x08: return GLFW_KEY_BACKSPACE;
        case 0x09: return GLFW_KEY_TAB;
        case 0x0D: return GLFW_KEY_ENTER;
        case 0x10: case 0xA0: return GLFW_KEY_LEFT_SHIFT;
        case 0xA1: return GLFW_KEY_RIGHT_SHIFT;
        case 0x11: case 0xA2: return GLFW_KEY_LEFT_CONTROL;
        case 0xA3: return GLFW_KEY_RIGHT_CONTROL;
        case 0x12: case 0xA4: return GLFW_KEY_LEFT_ALT;
        case 0xA5: return GLFW_KEY_RIGHT_ALT;
        case 0x14: return GLFW_KEY_CAPS_LOCK;
        case 0x1B: return GLFW_KEY_ESCAPE;
        case 0x20: return GLFW_KEY_SPACE;
        case 0x21: return GLFW_KEY_PAGE_UP;
        case 0x22: return GLFW_KEY_PAGE_DOWN;
        case 0x23: return GLFW_KEY_END;
        case 0x24: return GLFW_KEY_HOME;
        case 0x25: return GLFW_KEY_DPAD_LEFT;
        case 0x26: return GLFW_KEY_DPAD_UP;
        case 0x27: return GLFW_KEY_DPAD_RIGHT;
        case 0x28: return GLFW_KEY_DPAD_DOWN;
        case 0x2D: return GLFW_KEY_INSERT;
        case 0x2E: return GLFW_KEY_DELETE;
        case 0x6A: return GLFW_KEY_NUMPAD_MULTIPLY;
        case 0x6B: return GLFW_KEY_NUMPAD_ADD;
        case 0x6D: return GLFW_KEY_NUMPAD_SUBTRACT;
        case 0x6E: return GLFW_KEY_NUMPAD_DECIMAL;
        case 0x6F: return GLFW_KEY_NUMPAD_DIVIDE;
        case 0xBA: return GLFW_KEY_SEMICOLON;
        case 0xBB: return GLFW_KEY_EQUAL;
        case 0xBC: return GLFW_KEY_COMMA;
        case 0xBD: return GLFW_KEY_MINUS;
        case 0xBE: return GLFW_KEY_PERIOD;
        case 0xBF: return GLFW_KEY_SLASH;
        case 0xC0: return GLFW_KEY_GRAVE_ACCENT;
        case 0xDB: return GLFW_KEY_LEFT_BRACKET;
        case 0xDC: return GLFW_KEY_BACKSLASH;
        case 0xDD: return GLFW_KEY_RIGHT_BRACKET;
        case 0xDE: return GLFW_KEY_APOSTROPHE;
    }
    return 0;
}

// The touches come from the main thread, so the PC's keys do too
static void JavaOnKey(int key, int down) {
    int code = JavaKey(key);
    if (code) dispatch_async(dispatch_get_main_queue(), ^{ CallbackBridge_nativeSendKey(code, 0, down ? 1 : 0, 0); });
}

static void JavaOnPointer(int x, int y, unsigned flags, unsigned data) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (flags & 0x8000) CallbackBridge_nativeSendCursorPos(ACTION_MOVE, x, y);
        else if (flags & 1) CallbackBridge_nativeSendCursorPos(ACTION_MOVE_MOTION, x, y);
        static const int buttons[3] = {GLFW_MOUSE_BUTTON_LEFT, GLFW_MOUSE_BUTTON_RIGHT, GLFW_MOUSE_BUTTON_MIDDLE};
        for (int i = 0; i < 3; i++) {
            if (flags & 2u << i * 2) CallbackBridge_nativeSendMouseButton(buttons[i], 1, 0);
            if (flags & 4u << i * 2) CallbackBridge_nativeSendMouseButton(buttons[i], 0, 0);
        }
        if (flags & 0x180) CallbackBridge_nativeSendMouseButton(data == 2 ? GLFW_MOUSE_BUTTON_5 : GLFW_MOUSE_BUTTON_4, flags & 0x80 ? 1 : 0, 0);
        // On both axes, as from a mouse at this device: Minecraft takes it for a Mac (MC-121772)
        if (flags & 0x800) CallbackBridge_nativeSendScroll((int) data / 120.0, (int) data / 120.0);
    });
}

// One player: the first controller
static void JavaOnPad(int index, const SenderPad *pad) {
    if (index != 0) return;
    if (!pad) {
        [ControllerInput farButtons:NULL triggers:NULL sticks:NULL];
        return;
    }
    const uint8_t triggers[2] = {pad->leftTrigger, pad->rightTrigger};
    const int16_t sticks[4] = {pad->lx, pad->ly, pad->rx, pad->ry};
    [ControllerInput farButtons:&pad->buttons triggers:triggers sticks:sticks];
}

static void JavaLook(int out[6]) {
    // A controller moves the pointer too: the PC shows it there
    out[0] = isGrabbing ? 0 : (int) MAX(0, MIN(cursorX, windowWidth - 1));
    out[1] = isGrabbing ? 0 : (int) MAX(0, MIN(cursorY, windowHeight - 1));
    out[2] = !isGrabbing;
    out[3] = 1;
    out[4] = windowWidth;
    out[5] = windowHeight;
}

static void JavaText(const char *utf8) {
    NSString *text = @(utf8);
    if (!text) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSUInteger i = 0; i < text.length; i++) CallbackBridge_nativeSendChar([text characterAtIndex:i]);
    });
}

#pragma mark - The black screen while a PC shows the game

@interface CrystallDarkController : UIViewController
@end
@implementation CrystallDarkController
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

static UIWindow *darkWindow;
static CGSize darkSize; // the PC's, for Minecraft Java
static NSString *const brightnessKey = @"crystall.pc.brightness"; // kept on disk: Crystall may end while the screen is dark

static void Brightness(BOOL dark) {
    NSUserDefaults *kept = NSUserDefaults.standardUserDefaults;
    NSNumber *before = [kept objectForKey:brightnessKey];
    if (dark && !before) {
        [kept setObject:@(UIScreen.mainScreen.brightness) forKey:brightnessKey];
        UIScreen.mainScreen.brightness = 0;
    } else if (!dark && before) {
        UIScreen.mainScreen.brightness = before.doubleValue;
        [kept removeObjectForKey:brightnessKey];
    }
}

static UIViewController *Top(void);

// On the main thread
static void Dark(BOOL on) {
    UIViewController *game = UIWindow.mainWindow.rootViewController;
    if (![game isKindOfClass:SurfaceViewController.class]) game = Top();
    if ([game isKindOfClass:SurfaceViewController.class]) {
        SurfaceViewController *java = (SurfaceViewController *) game;
        CGSize size = on ? darkSize : CGSizeZero;
        if (!CGSizeEqualToSize(java.pcSize, size)) {
            java.pcSize = size;
            [java updateSavedResolution];
        }
    }
    Brightness(on);
    if (!on) {
        darkWindow.hidden = YES;
        darkWindow = nil;
        return;
    }
    UIWindowScene *scene = UIWindow.mainWindow.windowScene;
    if (darkWindow || !scene) return;
    // Over the game, whose pictures still go to the PC. Never the key window: the game keeps the keyboard
    darkWindow = [[UIWindow alloc] initWithWindowScene:scene];
    darkWindow.windowLevel = UIWindowLevelAlert - 1;
    CrystallDarkController *screen = [CrystallDarkController new];
    screen.view.backgroundColor = UIColor.blackColor;
    UILabel *hint = [UILabel new];
    hint.text = localize(@"crystall.pc.dark", nil);
    hint.textColor = [UIColor colorWithWhite:0.75 alpha:1];
    hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    hint.numberOfLines = 0;
    hint.textAlignment = NSTextAlignmentCenter;
    hint.translatesAutoresizingMaskIntoConstraints = NO;
    [screen.view addSubview:hint];
    [NSLayoutConstraint activateConstraints:@[
        [hint.centerXAnchor constraintEqualToAnchor:screen.view.centerXAnchor], [hint.centerYAnchor constraintEqualToAnchor:screen.view.centerYAnchor],
        [hint.widthAnchor constraintLessThanOrEqualToAnchor:screen.view.widthAnchor constant:-48],
    ]];
    [UIView animateWithDuration:1 delay:6 options:UIViewAnimationOptionAllowUserInteraction animations:^{ hint.alpha = 0; } completion:nil];
    UITapGestureRecognizer *twice = [[UITapGestureRecognizer alloc] initWithTarget:CrystallPC.class action:@selector(lightAgain)];
    twice.numberOfTapsRequired = 2;
    [screen.view addGestureRecognizer:twice];
    darkWindow.rootViewController = screen;
    darkWindow.hidden = NO;
}

#pragma mark - What the PC finds here

static NSString *const service = @"crystall.pc";

static NSMutableDictionary *Entry(NSString *account) {
    return [@{(id) kSecClass: (id) kSecClassGenericPassword, (id) kSecAttrService: service, (id) kSecAttrAccount: account} mutableCopy];
}

static NSData *Secret(NSString *account) {
    NSMutableDictionary *ask = Entry(account);
    ask[(id) kSecReturnData] = @YES;
    CFTypeRef found = NULL;
    return SecItemCopyMatching((__bridge CFDictionaryRef) ask, &found) == errSecSuccess ? CFBridgingRelease(found) : nil;
}

static BOOL Keep(NSString *account, NSData *data) {
    NSMutableDictionary *entry = Entry(account);
    SecItemDelete((__bridge CFDictionaryRef) entry);
    entry[(id) kSecValueData] = data;
    entry[(id) kSecAttrAccessible] = (id) kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef) entry, NULL) == errSecSuccess;
}

static NSString *Hex(NSData *data) {
    NSMutableString *out = [NSMutableString new];
    for (NSUInteger i = 0; i < data.length; i++) [out appendFormat:@"%02x", ((const uint8_t *) data.bytes)[i]];
    return out;
}

static UIWindowScene *Scene(void) {
    UIWindowScene *found = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (!found || scene.activationState == UISceneActivationStateForegroundActive) found = (UIWindowScene *) scene;
    }
    return found;
}

static UIViewController *Top(void) {
    UIViewController *top = UIWindow.mainWindow.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

static BOOL JavaRuns(void) { return [UIWindow.mainWindow.rootViewController isKindOfClass:SurfaceViewController.class] || [Top() isKindOfClass:SurfaceViewController.class]; }

// The size the PC wants for the game's picture
static CGSize WantedSize(NSDictionary *ask) {
    id width = ask[@"gameWidth"], height = ask[@"gameHeight"];
    if (![width isKindOfClass:NSNumber.class] || ![height isKindOfClass:NSNumber.class]) return CGSizeZero;
    int w = [width intValue] & ~1, h = [height intValue] & ~1;
    return w >= 640 && h >= 360 && w <= 2560 && h <= 1600 ? CGSizeMake(w, h) : CGSizeZero;
}

// Names and dates are in the preferences, the keys in the keychain. A key without a name (left from before Crystall was
// installed anew) opens nothing: it could not be seen or removed in the list.
extern void CrystallTapGameSound(void (*tap)(const float *samples, uint32_t frames, uint32_t channels, uint32_t rate)); // crystall_audio.m

static CrystallLinkInvite *invited; // under Home()
static NSString *const viewersChanged = @"CrystallViewersChanged";

static CrystallLinkKnown *Known(void) {
    static CrystallLinkKnown *known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        known = [[CrystallLinkKnown alloc] initWithLoad:^{
            NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:service] mutableCopy] ?: [NSMutableDictionary new];
            all[@"day"] = getPrefBool(@"general.pc_day") ? @YES : @NO;
            return (NSDictionary *) all;
        } save:^(NSDictionary *list) {
            NSMutableDictionary *all = [list mutableCopy];
            BOOL day = [all[@"day"] boolValue];
            [all removeObjectForKey:@"day"];
            [NSUserDefaults.standardUserDefaults setObject:all forKey:service];
            if (day != getPrefBool(@"general.pc_day")) setPrefObject(@"general.pc_day", day ? @YES : @NO);
        } key:^(NSString *account) { return Secret(account); } keep:^(NSString *account, NSData *key) {
            if (key) return Keep(account, key);
            SecItemDelete((__bridge CFDictionaryRef) Entry(account));
            return YES;
        }];
    });
    return known;
}

@interface CrystallPCHome : NSObject <CrystallLinkHome>
@end

@implementation CrystallPCHome {
    NSData *_me;
}

- (NSData *)ownIdentity {
    @synchronized (self) {
        if (!_me) _me = Secret(@"me");
        if (_me.length != 16) {
            uint8_t bytes[16];
            [NSUUID.UUID getUUIDBytes:bytes];
            _me = [NSData dataWithBytes:bytes length:16];
            Keep(@"me", _me);
        }
        return _me;
    }
}

- (CrystallLinkKnown *)known { return Known(); }
- (BOOL)ownDevices { return getPrefBool(@"general.pc_link"); }
- (CrystallLinkInvite *)invite { @synchronized (self) { return invited; } }
- (void)viewersChanged { dispatch_async(dispatch_get_main_queue(), ^{ [NSNotificationCenter.defaultCenter postNotificationName:viewersChanged object:nil]; }); }

- (NSDictionary *)state {
    __block NSMutableDictionary *state = [NSMutableDictionary new];
    OnMain(^{
        UIDevice *device = UIDevice.currentDevice;
        device.batteryMonitoringEnabled = YES;
        state[@"name"] = device.name;
        state[@"battery"] = @(device.batteryLevel < 0 ? 100 : (int) lrintf(device.batteryLevel * 100));
        state[@"charging"] = device.batteryState == UIDeviceBatteryStateCharging || device.batteryState == UIDeviceBatteryStateFull ? @YES : @NO; // a comparison in @() is a number, not true
        BOOL java = JavaRuns();
        NSString *opened = [CrystallGames openedGame];
        BOOL plays = !java && [CrystallGames engineGameRunning];
        if (java) state[@"game"] = Text(PLProfiles.current.selectedProfile[@"name"]).length ? PLProfiles.current.selectedProfile[@"name"] : @"Minecraft";
        else if (opened) state[@"game"] = opened;
        state[@"java"] = java ? @YES : @NO;
        state[@"streamable"] = (java ? isInputReady : plays) ? @YES : @NO;
    });
    struct utsname machine;
    uname(&machine);
    state[@"model"] = @(machine.machine);
    state[@"version"] = Text(NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]);
    NSDictionary *disk = [NSFileManager.defaultManager attributesOfFileSystemForPath:NSHomeDirectory() error:nil];
    state[@"free"] = disk[NSFileSystemFreeSize] ?: @0;
    return state;
}

- (NSArray<NSDictionary *> *)versions {
    NSMutableArray *out = [NSMutableArray new];
    OnMain(^{
        NSDictionary *profiles = PLProfiles.current.profiles;
        for (NSString *key in [profiles.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
            NSDictionary *profile = profiles[key];
            if (![profile isKindOfClass:NSDictionary.class]) continue;
            [out addObject:@{@"key": key, @"name": Text(profile[@"name"]).length ? profile[@"name"] : key, @"version": Text(profile[@"lastVersionId"]),
                             @"path": [CrystallShortcuts gameDirForProfile:profile]}];
        }
    });
    return out;
}

- (NSArray<NSDictionary *> *)games {
    if (!CrystallGames.engineInstalled) return @[];
    NSMutableArray *out = [NSMutableArray new];
    for (NSDictionary *game in CrystallGames.games) [out addObject:@{@"id": game[@"id"], @"title": game[@"title"], @"steam": Text(game[@"steam"])}];
    return out;
}

- (NSData *)iconOfVersion:(NSString *)key {
    __block NSString *icon;
    OnMain(^{ icon = Text([PLProfiles.current.profiles[key] isKindOfClass:NSDictionary.class] ? PLProfiles.current.profiles[key][@"icon"] : nil); });
    // Pictures inside the profile; one from the internet is not fetched for this
    return [icon hasPrefix:@"data:"] ? [NSData dataWithContentsOfURL:[NSURL URLWithString:icon]] : nil;
}

- (NSData *)logBefore:(BOOL)before {
    NSString *path = [NSString stringWithFormat:@"%s/%@", getenv("AME_HOME") ?: "", before ? @"latestlog.old.txt" : @"latestlog.txt"];
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
    unsigned long long size = 0, most = 1 << 20;
    if (![file seekToEndReturningOffset:&size error:nil]) return nil;
    [file seekToOffset:size > most ? size - most : 0 error:nil];
    NSData *end = [file readDataUpToLength:(NSUInteger) most error:nil];
    [file closeAndReturnError:nil];
    return end;
}

- (NSString *)play:(NSDictionary *)ask {
    __block NSString *problem = nil;
    OnMain(^{
        UIViewController *root = UIWindow.mainWindow.rootViewController;
        if (JavaRuns() || root.presentedViewController || CrystallGames.openedGame) {
            problem = @"Something is already open on the iPad. Close it there first.";
            return;
        }
        if ([ask[@"game"] isKindOfClass:NSString.class]) {
            for (NSDictionary *game in CrystallGames.games) {
                if (![game[@"id"] isEqual:ask[@"game"]]) continue;
                CGSize size = WantedSize(ask);
                CrystallWantGameSize([game[@"steam"] intValue], (int) size.width, (int) size.height);
                [CrystallGames openGame:game[@"id"] from:root];
                return;
            }
            problem = @"This game is not in Crystall.";
            return;
        }
        NSString *link = [CrystallShortcuts playLinkFor:Text(ask[@"instance"]) world:Text(ask[@"world"]).length ? ask[@"world"] : nil];
        if (![CrystallShortcuts handleURL:[NSURL URLWithString:link]]) problem = @"This version could not be started.";
    });
    return problem;
}

- (id)benchmark:(NSDictionary *)ask {
    __block id answer;
    OnMain(^{
        BOOL playing = JavaRuns() || CrystallGames.openedGame;
        if (!ask[@"tests"]) {
            NSMutableDictionary *state = [[CrystallBenchmark state] mutableCopy];
            state[@"playing"] = playing ? @YES : @NO;
            answer = state;
        } else if (playing || UIWindow.mainWindow.rootViewController.presentedViewController) {
            answer = @"Something is already open on the iPad. Close it there first.";
        } else {
            answer = [CrystallBenchmark start:ask[@"tests"] length:[ask[@"length"] isKindOfClass:NSNumber.class] ? [ask[@"length"] integerValue] : 1] ?: @{};
        }
    });
    return answer;
}

- (NSString *)codeForPC:(NSString *)name gone:(BOOL (^)(void))gone {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSString *typed = nil;
    __block UIWindow *window = nil;
    OnMain(^{
        UIWindowScene *scene = Scene();
        if (!scene || scene.activationState != UISceneActivationStateForegroundActive) {
            dispatch_semaphore_signal(done);
            return;
        }
        UIWindow *before = nil;
        for (UIWindow *one in scene.windows) if (one.isKeyWindow) before = one;
        window = [[UIWindow alloc] initWithWindowScene:scene];
        window.windowLevel = UIWindowLevelAlert + 1;
        window.backgroundColor = UIColor.clearColor;
        window.tintColor = UIWindow.mainWindow.tintColor;
        window.rootViewController = [UIViewController new];
        UIAlertController *question = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:localize(@"crystall.pc.title", nil), name]
            message:localize(@"crystall.pc.message", nil) preferredStyle:UIAlertControllerStyleAlert];
        __weak UIAlertController *weak = question;
        void (^answer)(NSString *) = ^(NSString *code) {
            typed = code;
            window.hidden = YES;
            [before makeKeyWindow]; // a game has the keyboard again
            dispatch_semaphore_signal(done);
        };
        UIAlertAction *connect = [UIAlertAction actionWithTitle:localize(@"crystall.stream.host.connect", nil) style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) { answer(weak.textFields.firstObject.text ?: @""); }];
        connect.enabled = NO;
        [question addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.keyboardType = UIKeyboardTypeNumberPad;
            field.textAlignment = NSTextAlignmentCenter;
            field.font = [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightMedium];
            field.placeholder = @"000000";
            field.accessibilityLabel = weak.title;
            [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
                UITextField *box = action.sender;
                NSMutableString *digits = [NSMutableString new];
                for (NSUInteger i = 0; i < box.text.length && digits.length < 6; i++) {
                    unichar c = [box.text characterAtIndex:i];
                    if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c];
                }
                if (![digits isEqualToString:box.text]) box.text = digits;
                connect.enabled = digits.length == 6;
            }] forControlEvents:UIControlEventEditingChanged];
        }];
        [question addAction:[UIAlertAction actionWithTitle:localize(@"crystall.stream.host.refuse", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) { answer(nil); }]];
        [question addAction:connect];
        question.preferredAction = connect;
        [window makeKeyAndVisible];
        [window.rootViewController presentViewController:question animated:YES completion:nil];
    });
    // Two minutes, or until the PC gives up
    for (int i = 0; i < 240; i++) {
        if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2)) == 0) break;
        if (i < 239 && !gone()) continue;
        OnMain(^{
            [window.rootViewController dismissViewControllerAnimated:NO completion:nil];
            window.hidden = YES;
            [UIWindow.mainWindow makeKeyWindow];
        });
        break;
    }
    OnMain(^{ window = nil; });
    return typed;
}

- (NSString *)stream:(NSDictionary *)wish to:(CrystallLinkPeer *)peer {
    __block BOOL java = NO, plays = NO;
    OnMain(^{
        java = JavaRuns() && isInputReady;
        plays = CrystallGames.engineGameRunning;
    });
    if (!java && !plays) return @"No game is running on the iPad.";
    NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libcrystallstream.dylib"];
    void *library = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    LinkSender sender = {0};
    if (library) sender = (LinkSender) {dlsym(library, "CrystallDirectStart"), dlsym(library, "CrystallDirectInput"), dlsym(library, "CrystallDirectStop")};
    if (!sender.start || !sender.input || !sender.stop) return @"This Crystall was built without streaming.";
    SenderEngine engine = {JavaOnKey, JavaOnPointer, JavaOnPad, JavaLook, CrystallTapGameSound, JavaText};
    if (!java) {
        engine = (SenderEngine) {
            .key = dlsym(RTLD_DEFAULT, "winios_post_key"), .pointer = dlsym(RTLD_DEFAULT, "winios_pointer"),
            .pad = dlsym(RTLD_DEFAULT, "crystall_gamepad_far"), .look = dlsym(RTLD_DEFAULT, "crystall_pointer_look"),
            .tap = dlsym(RTLD_DEFAULT, "crystall_audio_set_tap"),
        };
        if (!engine.pad || !engine.look) return @"The game engine in this Crystall is too old for streaming.";
    }
    // Several may see the game at once: the screen may sleep again when the last one is gone. A guest changes nothing here
    static int seen;
    static BOOL awake;
    BOOL guest = peer.guest;
    OnMain(^{
        if (!seen++) awake = UIApplication.sharedApplication.idleTimerDisabled;
        UIApplication.sharedApplication.idleTimerDisabled = YES;
        if (guest) return;
        darkSize = java ? WantedSize(wish) : CGSizeZero;
        if ([wish[@"dark"] isKindOfClass:NSNumber.class] && [wish[@"dark"] boolValue]) Dark(YES);
    });
    // Asked between pictures: must not wait for the main thread
    __block BOOL there = YES;
    // Zink draws into memory
    CrystallShowPixels = (void (*)(const void *, int, int)) dlsym(library, "CrystallDirectPixels");
    unsigned before = CrystallPicturesDrawn;
    NSString *problem = CrystallLinkStream(peer, wish, engine, sender, ^{
        dispatch_async(dispatch_get_main_queue(), ^{ there = java ? JavaRuns() : CrystallGames.engineGameRunning; });
        return there;
    }, ^NSString *(double seconds) {
        if (!java) return seconds < 60 ? nil : @"No picture came from the game. Is it on the screen of the device?";
        // While Forge and Cleanroom load their mods for old versions, the game draws nothing, often for minutes
        BOOL drawn = CrystallPicturesDrawn - before > 60;
        if (!drawn && !(CrystallDrawsWithVulkan && seconds > 60)) return nil;
        return @"No picture came from the game. Choose the Metal or MobileGlues renderer in the version's settings in Crystall; a game that draws with Vulkan cannot be streamed.";
    }, ^(BOOL on) { dispatch_async(dispatch_get_main_queue(), ^{ Dark(on); }); });
    OnMain(^{
        if (!guest) Dark(NO);
        if (!--seen) UIApplication.sharedApplication.idleTimerDisabled = awake;
    });
    return problem;
}

@end

#pragma mark -

@interface CrystallPC () <NSNetServiceDelegate>
@end

@implementation CrystallPC

static CrystallPCHome *Home(void) {
    static CrystallPCHome *home;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ home = [CrystallPCHome new]; });
    return home;
}

+ (NSString *)viewersChanged { return viewersChanged; }

+ (NSArray<NSDictionary *> *)versions { return [Home() versions]; }
+ (NSData *)identity { return Home().ownIdentity; }
+ (NSData *)secret:(NSString *)account { return Secret(account); }
+ (void)keep:(NSData *)secret as:(NSString *)account { Keep(account, secret); }

static CrystallLink *server; // "link" is a function of the system
static NSNetService *bonjour;
static uint16_t port;
static CrystallFar *far; // friends in other networks
static NSData *farSecret; // the same while one shares: who was in finds the way back

+ (void)lightAgain { Dark(NO); }

+ (void)update {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!darkWindow) Brightness(NO); // Crystall ended while the screen was dark
        // iPadOS ends an app's connections while it sleeps: a new start each time it comes back
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { Dark(NO); [self stop]; }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [self update]; }];
    });
    BOOL own = getPrefBool(@"general.pc_link"), guests = Home().invite != nil;
    if (!own && !guests) {
        [self stop];
        return;
    }
    if (!own) [server cutGuests:NO];
    if (server) [self announce];
    if (server || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
        [self callFar];
        return;
    }
    server = [[CrystallLink alloc] initWithHome:Home()];
    port = [server startOnPort:51515];
    if (!port) {
        server = nil;
        return;
    }
    [self callFar];
    bonjour = [[NSNetService alloc] initWithDomain:@"" type:@"_crystall._tcp" name:@"" port:port];
    [self announce];
    [bonjour publish];
}

// Other devices see that there is something to watch, but nothing about the code
+ (void)announce {
    [bonjour setTXTRecordData:[NSNetService dataFromTXTRecordDictionary:@{@"share": [Home().invite ? @"1" : @"0" dataUsingEncoding:NSUTF8StringEncoding]}]];
}

// With an invitation this device also waits at the relay, and only then
+ (void)callFar {
    NSString *code = server ? Home().invite.code : nil;
    if (!code) {
        [far stop];
        far = nil;
        return;
    }
    if (!farSecret) {
        uint8_t bytes[32];
        if (SecRandomCopyBytes(kSecRandomDefault, sizeof(bytes), bytes) != errSecSuccess) return;
        farSecret = [NSData dataWithBytes:bytes length:sizeof(bytes)];
    }
    if (!far) {
        CrystallLink *now = server;
        far = [[CrystallFar alloc] initWithServer:CrystallFar.server secret:farSecret took:^(int socket) { [now take:socket]; }];
        far.changed = ^{ [Home() viewersChanged]; };
    }
    far.code = code;
}

+ (BOOL)everywhere { return far.ready; }

#pragma mark Guests

+ (NSString *)inviteCode { return Home().invite.code; }

+ (void)invite:(void (^)(BOOL))done {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CrystallPCHome *home = Home();
        CrystallLinkInvite *now = home.invite;
        if (now) [now renew];
        else {
            now = [[CrystallLinkInvite alloc] initWithIdentity:home.ownIdentity];
            @synchronized (home) { invited = now; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self update];
            if (done) done(now && server);
        });
    });
}

+ (void)endInvite {
    @synchronized (Home()) { invited = nil; }
    [server cutGuests:YES];
    [far stop];
    far = nil;
    farSecret = nil;
    [self update];
}

+ (NSArray<NSDictionary *> *)viewers { return server.viewers ?: @[]; }

+ (void)kick:(NSString *)viewer done:(void (^)(void))done {
    NSData *identity = CrystallLinkIdentity(viewer);
    CrystallLink *now = server;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (identity) [now kick:identity];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self callFar]; // the code is another one now
            if (done) done();
        });
    });
}

+ (BOOL)gameRuns { return JavaRuns() || CrystallGames.engineGameRunning; }

+ (void)stop {
    [bonjour stop];
    bonjour = nil;
    [far stop];
    far = nil;
    [server stop];
    server = nil;
}

+ (NSString *)address {
    if (!server) return nil;
    NSString *found = nil;
    struct ifaddrs *all = NULL;
    if (getifaddrs(&all) != 0) return nil;
    for (struct ifaddrs *one = all; one; one = one->ifa_next) {
        // en0 is the Wi-Fi, further ones are cables
        if (!one->ifa_addr || one->ifa_addr->sa_family != AF_INET || strncmp(one->ifa_name, "en", 2) || !(one->ifa_flags & IFF_UP)) continue;
        char text[INET_ADDRSTRLEN];
        inet_ntop(AF_INET, &((struct sockaddr_in *) one->ifa_addr)->sin_addr, text, sizeof(text));
        if (!strncmp(text, "169.254.", 8)) continue;
        if (!found || !strcmp(one->ifa_name, "en0")) found = [NSString stringWithFormat:@"%s:%d", text, port];
    }
    freeifaddrs(all);
    return found;
}

+ (NSArray<NSDictionary *> *)pcs { return Known().list; }

+ (void)forget:(NSString *)pc block:(BOOL)block {
    NSData *identity = CrystallLinkIdentity(pc);
    if (!identity) return;
    [Known() forget:identity block:block];
    [server cut:identity];
}

+ (void)unblock:(NSString *)pc {
    NSData *identity = CrystallLinkIdentity(pc);
    if (identity) [Known() unblock:identity];
}

+ (void)dayChanged:(BOOL)on { Known().day = on; }

@end
