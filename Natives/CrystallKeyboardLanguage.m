// iOS chooses the keyboard of an app by the language the app runs in. With Crystall set to English on a German iPad every
// field opened the English keyboard. Here it is the one of the iPad's language, or the one last switched to in Crystall
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kLast = @"crystall.keyboard.language";
static BOOL shown;

static NSArray<NSString *> *wantedLanguages(void) {
    NSMutableArray *wanted = [NSMutableArray new];
    NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:kLast];
    if (last) [wanted addObject:last];
    // The iPad's own list; what Crystall was set to is only in the app's settings
    id device = [NSUserDefaults.standardUserDefaults persistentDomainForName:NSGlobalDomain][@"AppleLanguages"]
        ?: CFBridgingRelease(CFPreferencesCopyValue(CFSTR("AppleLanguages"), kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if ([device isKindOfClass:NSArray.class] && [[device firstObject] isKindOfClass:NSString.class]) [wanted addObject:[device firstObject]];
    return wanted;
}

static UITextInputMode *wantedMode(void) {
    NSArray<UITextInputMode *> *modes = UITextInputMode.activeInputModes;
    for (NSString *language in wantedLanguages()) {
        for (UITextInputMode *mode in modes) if ([mode.primaryLanguage isEqualToString:language]) return mode;
        NSString *code = [language componentsSeparatedByString:@"-"].firstObject;
        for (UITextInputMode *mode in modes) {
            if ([[mode.primaryLanguage componentsSeparatedByString:@"-"].firstObject isEqualToString:code]) return mode;
        }
    }
    return nil;
}

static void useWantedMode(Class class) {
    SEL name = @selector(textInputMode);
    Method method = class ? class_getInstanceMethod(class, name) : NULL;
    if (!method) return;
    UITextInputMode *(*before)(id, SEL) = (void *)method_getImplementation(method);
    class_replaceMethod(class, name, imp_implementationWithBlock(^UITextInputMode *(id field) {
        return wantedMode() ?: before(field, name);
    }), method_getTypeEncoding(method));
    // iOS only asks a field for its language when the field has a name for what is typed there. Empty: nothing is kept for it
    class_replaceMethod(class, @selector(textInputContextIdentifier), imp_implementationWithBlock(^NSString *(id field) { return @""; }), "@@:");
}

@interface CrystallKeyboardLanguage : NSObject
@end

@implementation CrystallKeyboardLanguage

+ (void)load {
    useWantedMode(UITextField.class);
    useWantedMode(UITextView.class);
    useWantedMode(NSClassFromString(@"WKContentView")); // the fields on Crystall's pages
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIKeyboardDidShowNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { shown = YES; }];
    [center addObserverForName:UIKeyboardWillHideNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { shown = NO; }];
    // Switched with the globe while the keyboard is there: that one from now on
    [center addObserverForName:UITextInputCurrentInputModeDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (!shown || ![UITextInputMode respondsToSelector:@selector(currentInputMode)]) return;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        NSString *language = [UITextInputMode currentInputMode].primaryLanguage;
#pragma clang diagnostic pop
        if (!language.length || [@[@"emoji", @"dictation"] containsObject:language]) return;
        [NSUserDefaults.standardUserDefaults setObject:language forKey:kLast];
    }];
}

@end
