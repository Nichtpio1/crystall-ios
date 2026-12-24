#import "CrystallBestSettings.h"
#import "CrystallQuickInstall.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "config.h"
#import "environ.h"
#import "utils.h"

static NSString *Say(NSString *key) { return localize([@"crystall.best." stringByAppendingString:key], nil); }

@implementation CrystallBestSettings

// Crystall Metal draws 1.21.6 to 1.21.11 with Fabric, and 26.1 and newer (JavaLauncher.m). It switches Sodium and Iris off,
// so who has shader packs keeps the renderer that can show them
static BOOL MetalFits(void) {
    NSDictionary *target = [CrystallQuickInstall targetOfSelectedProfile];
    NSString *mc = target[@"mc"], *mods = [[CrystallQuickInstall gameFolder] stringByAppendingPathComponent:@"mods"];
    if (!mc.length) return NO;
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:mods error:nil])
        if ([file.lowercaseString hasPrefix:@"iris"] && [file.lowercaseString hasSuffix:@".jar"]) return NO;
    if ([@[@"1.21.6", @"1.21.7", @"1.21.8", @"1.21.9", @"1.21.10", @"1.21.11"] containsObject:mc]) return [target[@"loader"] isEqualToString:@"fabric"];
    NSArray<NSString *> *parts = [mc componentsSeparatedByString:@"."];
    return parts.count >= 2 && parts[0].intValue == 26 && parts[1].intValue >= 1;
}

// options.txt: only these lines, the rest stays as it is
static void SetOptions(NSDictionary<NSString *, NSString *> *wanted) {
    NSString *path = [[CrystallQuickInstall gameFolder] stringByAppendingPathComponent:@"options.txt"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    // There but not readable: better left alone
    if (!text && [NSFileManager.defaultManager fileExistsAtPath:path]) return;
    NSMutableArray<NSString *> *lines = [[text componentsSeparatedByString:@"\n"] ?: @[] mutableCopy];
    while (lines.count && !lines.lastObject.length) [lines removeLastObject];
    for (NSString *key in wanted) {
        NSString *start = [key stringByAppendingString:@":"], *line = [start stringByAppendingString:wanted[key]];
        NSUInteger at = [lines indexOfObjectPassingTest:^BOOL(NSString *one, NSUInteger i, BOOL *stop) { return [one hasPrefix:start]; }];
        if (at == NSNotFound) [lines addObject:line];
        else lines[at] = line;
    }
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

+ (void)askFrom:(UIViewController *)screen changed:(void (^)(void))changed {
    double gigabytes = NSProcessInfo.processInfo.physicalMemory / 1e9;
    BOOL metal = MetalFits(), strong = gigabytes > 7, middle = gigabytes > 5;
    int resolution = strong ? 100 : middle ? 85 : 70, distance = strong ? 10 : middle ? 7 : 5;
    int memory = (int)((NSProcessInfo.processInfo.physicalMemory >> 20) * 0.25);
    NSString *name = [PLProfiles.current.selectedProfile[@"name"] isKindOfClass:NSString.class] ? PLProfiles.current.selectedProfile[@"name"] : @"Minecraft";
    NSString *text = [NSString stringWithFormat:Say(@"text"), Say(metal ? @"metal" : @"auto"), resolution, memory, distance, name];
    if (metal) text = [text stringByAppendingFormat:@"\n\n%@", Say(@"metal.note")];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:Say(@"title") message:text preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *use = [UIAlertAction actionWithTitle:Say(@"use") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        setPrefObject(@"video.renderer", metal ? @ RENDERER_NAME_METAL : @"auto");
        setPrefObject(@"video.resolution", @(resolution));
        setPrefObject(@"video.max_framerate", @YES);
        setPrefObject(@"java.auto_ram", @YES);
        NSString *view = [NSString stringWithFormat:@"%d", distance];
        SetOptions(@{@"renderDistance": view, @"simulationDistance": @"5", @"mipmapLevels": strong ? @"2" : @"0", @"particles": @"1", @"entityShadows": strong ? @"true" : @"false", @"enableVsync": @"true"});
        changed();
    }];
    [ask addAction:use];
    ask.preferredAction = use;
    [screen presentViewController:ask animated:YES completion:nil];
}

@end
