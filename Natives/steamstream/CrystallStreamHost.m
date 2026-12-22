// A game that runs here, on the Steam of the player's PC: the two things the player sees of it, the question for the PC's
// code and a note that the PC shows the game. The work is in sender.m; CrystallGames.m starts it with the engine.
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "sender.h"

@interface CrystallStreamHost : NSObject
@end

static CrystallSender *sender;
static NSString *(^translateHost)(NSString *key);
static UIWindow *window; // above the game and its buttons, only while it asks
static UIView *note;

static NSString *H(NSString *key) {
    key = [@"crystall.stream.host." stringByAppendingString:key];
    return translateHost ? translateHost(key) : key;
}

static UIWindowScene *Scene(void) {
    UIWindowScene *found = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (!found || scene.activationState == UISceneActivationStateForegroundActive) found = (UIWindowScene *) scene;
    }
    return found;
}

static UIWindow *Above(UIWindowScene *scene) {
    UIWindow *above = [[UIWindow alloc] initWithWindowScene:scene];
    above.windowLevel = UIWindowLevelAlert + 1;
    above.backgroundColor = UIColor.clearColor;
    above.rootViewController = [UIViewController new];
    return above;
}

@implementation CrystallStreamHost

+ (void)startInDrive:(NSString *)drive strings:(NSString *(^)(NSString *key))strings {
    translateHost = [strings copy];
    if (sender) return;
    SenderEngine engine = {
        .key = dlsym(RTLD_DEFAULT, "winios_post_key"),
        .pointer = dlsym(RTLD_DEFAULT, "winios_pointer"),
        .pad = dlsym(RTLD_DEFAULT, "crystall_gamepad_far"),
        .look = dlsym(RTLD_DEFAULT, "crystall_pointer_look"),
        .tap = dlsym(RTLD_DEFAULT, "crystall_audio_set_tap"),
    };
    // An engine from before this has no helper that could ask
    if (!engine.pad || !engine.look) return;
    sender = [[CrystallSender alloc] initWithDrive:[NSURL fileURLWithPath:drive isDirectory:YES] engine:engine];
    sender.codeWanted = ^{ [self askForCode]; };
    sender.codeOver = ^{ [self closeQuestion]; };
    sender.streaming = ^(BOOL streaming) {
        static BOOL before; // the engine keeps the screen on too, and still wants it afterwards
        if (streaming) before = UIApplication.sharedApplication.idleTimerDisabled;
        UIApplication.sharedApplication.idleTimerDisabled = streaming || before;
        if (streaming) [self closeQuestion];
        [self show:H(streaming ? @"playing" : @"ended")];
    };
    [sender start];
}

+ (void)closeQuestion {
    if (!window) return;
    UIWindow *old = window;
    window = nil;
    [old.rootViewController dismissViewControllerAnimated:NO completion:nil];
    old.hidden = YES;
}

+ (void)askForCode {
    [self closeQuestion];
    UIWindowScene *scene = Scene();
    if (!scene) {
        [sender answerCode:nil];
        return;
    }
    UIWindow *before = nil;
    for (UIWindow *one in scene.windows) if (one.isKeyWindow) before = one;
    UIAlertController *question = [UIAlertController alertControllerWithTitle:H(@"title") message:H(@"message") preferredStyle:UIAlertControllerStyleAlert];
    __weak UIAlertController *weak = question;
    void (^answer)(NSString *) = ^(NSString *code) {
        [sender answerCode:code];
        window.hidden = YES;
        window = nil;
        [before makeKeyWindow]; // the game has the keyboard again
    };
    UIAlertAction *connect = [UIAlertAction actionWithTitle:H(@"connect") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        answer(weak.textFields.firstObject.text);
    }];
    connect.enabled = NO;
    [question addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.textAlignment = NSTextAlignmentCenter;
        field.font = [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightMedium];
        field.placeholder = @"0000";
        field.accessibilityLabel = H(@"title");
        [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
            UITextField *typed = action.sender;
            NSMutableString *digits = [NSMutableString new];
            for (NSUInteger i = 0; i < typed.text.length && digits.length < 4; i++) {
                unichar c = [typed.text characterAtIndex:i];
                if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c];
            }
            if (![digits isEqualToString:typed.text]) typed.text = digits;
            connect.enabled = digits.length == 4;
        }] forControlEvents:UIControlEventEditingChanged];
    }];
    [question addAction:[UIAlertAction actionWithTitle:H(@"refuse") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) { answer(nil); }]];
    [question addAction:connect];
    question.preferredAction = connect;
    window = Above(scene);
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [window makeKeyAndVisible];
    [window.rootViewController presentViewController:question animated:YES completion:nil];
}

// A few seconds at the top; touches go through to the game
+ (void)show:(NSString *)text {
    UIWindowScene *scene = Scene();
    UIWindow *top = nil;
    for (UIWindow *one in scene.windows) {
        if (!one.hidden && one.alpha > 0 && one != window && (!top || one.windowLevel >= top.windowLevel)) top = one;
    }
    if (!top) return;
    [note removeFromSuperview];
    UILabel *label = [UILabel new];
    NSTextAttachment *symbol = [NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:@"desktopcomputer"] imageWithTintColor:UIColor.whiteColor]];
    NSMutableAttributedString *line = [[NSAttributedString attributedStringWithAttachment:symbol] mutableCopy];
    [line appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:text]]];
    [line addAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightMedium], NSForegroundColorAttributeName: UIColor.whiteColor}
                  range:NSMakeRange(0, line.length)];
    label.attributedText = line;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *pill = [UIView new];
    pill.userInteractionEnabled = NO;
    pill.backgroundColor = [UIColor colorWithRed:0x8b/255.0 green:0x46/255.0 blue:0xc8/255.0 alpha:0.95];
    pill.layer.cornerRadius = 17;
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    [pill addSubview:label];
    [top addSubview:pill];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:16],
        [label.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-16],
        [label.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [pill.heightAnchor constraintEqualToConstant:34],
        [pill.centerXAnchor constraintEqualToAnchor:top.centerXAnchor],
        [pill.topAnchor constraintEqualToAnchor:top.safeAreaLayoutGuide.topAnchor constant:12],
    ]];
    note = pill;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ pill.alpha = 0; } completion:^(BOOL done) { [pill removeFromSuperview]; }];
    });
}

@end
