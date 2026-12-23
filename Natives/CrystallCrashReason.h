#import <Foundation/Foundation.h>

// Reads in Minecraft's log why it ended. No UIKit, so that scripts/crash_test.sh can try it on a Mac
@interface CrystallCrashReason : NSObject
// The localization key's end (crystall.crash.<kind>) and what goes into its text
@property(nonatomic) NSString *kind;
@property(nonatomic) NSArray<NSString *> *names;
// Mods (their ids) to get, and to get in another version; mods to switch off
@property(nonatomic) NSArray<NSString *> *missing, *replace, *off;
// nil: nothing known was found
+ (instancetype)in:(NSString *)log;
@end
