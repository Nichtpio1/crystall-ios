#import "CrystallMod.h"
#import "PLProfiles.h"

static NSString *const Key = @"crystallMod";

@implementation CrystallMod

+ (NSString *)pathForMinecraft:(NSString *)version loader:(NSString *)loader {
    if (![version isKindOfClass:NSString.class] || !([loader isEqual:@"fabric"] || [loader isEqual:@"quilt"])) return nil;
    NSString *name = @{@"1.21.11": @"crystall-1.21.11.jar"}[version];
    NSString *path = name ? [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[@"mod" stringByAppendingPathComponent:name]] : nil;
    return path && [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
}

+ (NSString *)pathForLaunch:(id)launchTarget {
    if (![launchTarget isKindOfClass:NSDictionary.class] || ![self isOnFor:(NSDictionary *)PLProfiles.current.selectedProfile]) return nil;
    NSString *mainClass = launchTarget[@"mainClass"];
    BOOL fabric = [mainClass isKindOfClass:NSString.class] && [mainClass containsString:@"fabricmc"];
    return [self pathForMinecraft:launchTarget[@"inheritsFrom"] ?: launchTarget[@"id"] loader:fabric ? @"fabric" : nil];
}

+ (BOOL)isOnFor:(NSDictionary *)profile {
    return [profile isKindOfClass:NSDictionary.class] && [profile[Key] isEqual:@"on"];
}

+ (BOOL)switch:(BOOL)on forProfile:(NSString *)key {
    NSMutableDictionary *profile = key ? (NSMutableDictionary *)PLProfiles.current.profiles[key] : nil;
    if (![profile isKindOfClass:NSMutableDictionary.class]) return NO;
    profile[Key] = on ? @"on" : @"off";
    [PLProfiles.current save];
    return YES;
}

@end
