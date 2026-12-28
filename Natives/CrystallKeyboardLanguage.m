// iOS offers an app the keyboards of the language it believes the app runs in. Crystall set to English used to say so to
// iOS, and a German iPad then had the English keyboard here and only here. Crystall translates its own texts (localize),
// so iOS does not have to know: it is an app like every other one, with the keyboard of the other ones.
// Only a language that is written in the other direction still has to be told, the whole layout turns around with it
#import <Foundation/Foundation.h>

void CrystallUseLanguage(NSString *language); // utils.h

static NSString *const kLanguages = @"AppleLanguages";

void CrystallUseLanguage(NSString *language) {
    NSUserDefaults *mine = NSUserDefaults.standardUserDefaults;
    // The device's own list; this app's comes before it
    id all = [mine persistentDomainForName:NSGlobalDomain][kLanguages]
        ?: CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef) kLanguages, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    NSArray *device = [all isKindOfClass:NSArray.class] ? all : @[];
    NSString *first = [device.firstObject isKindOfClass:NSString.class] ? device.firstObject : @"en";
    BOOL turned = language.length && ![language isEqualToString:@"system"]
        && ([NSLocale characterDirectionForLanguage:language] == NSLocaleLanguageDirectionRightToLeft) != ([NSLocale characterDirectionForLanguage:first] == NSLocaleLanguageDirectionRightToLeft);
    if (turned) [mine setObject:[@[language] arrayByAddingObjectsFromArray:device] forKey:kLanguages];
    else [mine removeObjectForKey:kLanguages];
}

@interface CrystallKeyboardLanguage : NSObject
@end
@implementation CrystallKeyboardLanguage

// What Crystall up to 1.0b143 has told iOS, once. Later it can only be the player's own choice in the iPad's settings
+ (void)load {
    NSUserDefaults *mine = NSUserDefaults.standardUserDefaults;
    static NSString *const done = @"crystall.language.own";
    if ([mine boolForKey:done]) return;
    [mine setBool:YES forKey:done];
    [mine removeObjectForKey:@"crystall.keyboard.language"];
    NSString *me = NSBundle.mainBundle.bundleIdentifier;
    id told = me ? [mine persistentDomainForName:me][kLanguages] : nil;
    if ([told isKindOfClass:NSArray.class] && [[told firstObject] isKindOfClass:NSString.class]) CrystallUseLanguage([told firstObject]);
}

@end
