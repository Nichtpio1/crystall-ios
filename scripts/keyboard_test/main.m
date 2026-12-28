// Which keyboard does iOS open for a text field? keyboard_test.sh builds this with and without CrystallKeyboardLanguage.m
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static id ask(id object, NSString *name) {
    SEL s = NSSelectorFromString(name);
    if (![object respondsToSelector:s]) return @"(not there)";
    Method m = class_getInstanceMethod(object_getClass(object), s);
    char type[8]; method_getReturnType(m, type, sizeof type);
    if (type[0] != '@') return @"(no object)";
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, s); } @catch (NSException *e) { return e.reason; }
}
static id controller(void) { return ask(NSClassFromString(@"UIKeyboardInputModeController"), @"sharedInputModeController"); }
static NSString *mode(void) { return [NSString stringWithFormat:@"%@", ask(ask(controller(), @"currentInputMode"), @"identifier")]; }
static void say(NSString *text) {
    FILE *f = fopen([NSString stringWithFormat:@"%s/log", getenv("OUT")].UTF8String, "a");
    fprintf(f, "%s\n", text.UTF8String); fclose(f);
}

@interface Scene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic) UIWindow *window;
@end
@implementation Scene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.view.backgroundColor = UIColor.whiteColor;
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(20, 80, 300, 40)];
    field.borderStyle = UITextBorderStyleRoundedRect;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.window.rootViewController.view addSubview:field];
    [self.window makeKeyAndVisible];
    NSString *press = NSProcessInfo.processInfo.environment[@"PRESS"];
    void (^at)(double, dispatch_block_t) = ^(double t, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, t * NSEC_PER_SEC), dispatch_get_main_queue(), b); };
    at(1, ^{
        NSMutableArray *all = [NSMutableArray new];
        for (UITextInputMode *m in UITextInputMode.activeInputModes) [all addObject:m.primaryLanguage ?: @"?"];
        say([NSString stringWithFormat:@"  app in %@, iPad %@, keyboards %@", NSBundle.mainBundle.preferredLocalizations.firstObject,
            [[NSUserDefaults.standardUserDefaults persistentDomainForName:NSGlobalDomain][@"AppleLanguages"] firstObject], [all componentsJoinedByString:@" "]]);
        if (getenv("NAMES")) {
            unsigned n; Method *list = class_copyMethodList(NSClassFromString(@"UIKeyboardInputModeController"), &n);
            for (unsigned i = 0; i < n; i++) {
                NSString *name = NSStringFromSelector(method_getName(list[i]));
                if ([name containsString:@":"] || ![name.lowercaseString containsString:@"mode"] || ![name.lowercaseString containsString:@"last"] && ![name.lowercaseString containsString:@"current"] && ![name.lowercaseString containsString:@"prefer"] && ![name.lowercaseString containsString:@"default"]) continue;
                NSString *value = [NSString stringWithFormat:@"%@", ask(controller(), name)];
                say([NSString stringWithFormat:@"    %@ = %@", name, [[value stringByReplacingOccurrencesOfString:@"\n" withString:@" "] substringToIndex:MIN(value.length, 160)]]);
            }
            say([NSString stringWithFormat:@"    keyboard settings: %@", [[NSUserDefaults alloc] initWithSuiteName:@"com.apple.keyboard.preferences"].dictionaryRepresentation[@"KeyboardLastUsed"]]);
        }
        [field becomeFirstResponder];
    });
    at(4, ^{
        say([NSString stringWithFormat:@"  OPENS %@", mode()]);
        [@"" writeToFile:[NSString stringWithFormat:@"%s/picture", getenv("OUT")] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    });
    // The globe key
    at(7, ^{
        if (!press) return;
        for (UITextInputMode *m in UITextInputMode.activeInputModes) if ([m.primaryLanguage hasPrefix:press]) {
            id keyboard = ask(NSClassFromString(@"UIKeyboardImpl"), @"activeInstance");
            NSString *name = ask(m, @"identifier");
            SEL s = NSSelectorFromString(@"setInputMode:userInitiated:");
            if ([keyboard respondsToSelector:s]) ((void (*)(id, SEL, id, BOOL))objc_msgSend)(keyboard, s, name, YES);
            else say(@"  no way to press the globe");
            break;
        }
    });
    at(8.5, ^{ if (press) { say([NSString stringWithFormat:@"  globe pressed: %@", mode()]); [field resignFirstResponder]; } });
    at(9.5, ^{ if (press) [field becomeFirstResponder]; });
    at(11.5, ^{
        if (press) say([NSString stringWithFormat:@"  opened again: %@", mode()]);
        [@"" writeToFile:[NSString stringWithFormat:@"%s/done", getenv("OUT")] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    });
}
@end
@interface App : UIResponder <UIApplicationDelegate>
@end
@implementation App
@end
int main(int argc, char **argv) { @autoreleasepool {
    // As Crystall up to 1.0b143 left it behind
    if (getenv("SEED")) {
        [NSUserDefaults.standardUserDefaults setObject:@[@(getenv("SEED"))] forKey:@"AppleLanguages"];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"crystall.language.own"];
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        [@"" writeToFile:[NSString stringWithFormat:@"%s/done", getenv("OUT")] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        exit(0);
    }
    return UIApplicationMain(argc, argv, nil, @"App"); } }
