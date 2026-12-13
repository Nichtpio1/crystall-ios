#import "CrystallUpdateCheck.h"
#import "utils.h"

static NSString *const CUCSourceURL = @"https://raw.githubusercontent.com/Nichtpio1/crystall-ios/main/source.json";
static NSString *const CUCReleasesURL = @"https://github.com/Nichtpio1/crystall-ios/releases";
static NSString *const CUCSkipKey = @"CrystallUpdateSkippedBuild";

@implementation CrystallUpdateCheck

+ (NSInteger)installedBuild {
    NSString *build = NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"];
    // CI sets the plain beta number; a local build has "1.0" and is not checked
    if (![build isKindOfClass:NSString.class] || build.length == 0 ||
        [build rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) {
        return 0;
    }
    return build.integerValue;
}

+ (NSString *)installedVersion {
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"?";
    return version;
}

// done(newest, error) on the main queue; newest has version, build, notes
+ (void)fetchNewest:(void (^)(NSDictionary *newest, NSString *error))done {
    NSURLComponents *url = [NSURLComponents componentsWithString:CUCSourceURL];
    // Past caches on the way
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"t" value:@((long)NSDate.date.timeIntervalSince1970 / 60).stringValue]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    request.timeoutInterval = 15;
    request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *newest = nil;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *apps = [json isKindOfClass:NSDictionary.class] ? json[@"apps"] : nil;
        for (NSDictionary *app in [apps isKindOfClass:NSArray.class] ? apps : @[]) {
            if (![app isKindOfClass:NSDictionary.class]) continue;
            NSArray *versions = app[@"versions"];
            NSDictionary *latest = [versions isKindOfClass:NSArray.class] && [versions.firstObject isKindOfClass:NSDictionary.class] ? versions.firstObject : app;
            NSString *version = latest[@"version"];
            id build = latest[@"buildVersion"];
            if (![version isKindOfClass:NSString.class]) continue;
            NSInteger number = [build respondsToSelector:@selector(integerValue)] ? [build integerValue] : 0;
            if (number == 0) {
                // "1.0b29" -> 29
                NSRange b = [version rangeOfString:@"b" options:NSBackwardsSearch];
                if (b.location != NSNotFound) number = [version substringFromIndex:b.location + 1].integerValue;
            }
            NSString *notes = [latest[@"localizedDescription"] isKindOfClass:NSString.class] ? latest[@"localizedDescription"] : @"";
            newest = @{@"version": version, @"build": @(number), @"notes": notes};
            break;
        }
        NSString *problem = newest ? nil : (error.localizedDescription ?: localize(@"crystall.update.unreadable", nil));
        dispatch_async(dispatch_get_main_queue(), ^{
            done(newest, problem);
        });
    }] resume];
}

// Only the list of changes from the release notes, kept short
+ (NSString *)changesFrom:(NSString *)notes {
    NSRange start = [notes rangeOfString:@"Changes:"];
    NSString *changes = start.location == NSNotFound ? notes : [notes substringFromIndex:NSMaxRange(start)];
    changes = [changes stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (changes.length > 600) changes = [[changes substringToIndex:600] stringByAppendingString:@"…"];
    return changes;
}

+ (void)present:(UIAlertController *)alert on:(UIViewController *)screen {
    UIViewController *top = screen;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    [top presentViewController:alert animated:YES completion:nil];
}

+ (void)showUpdate:(NSDictionary *)newest on:(UIViewController *)screen offerSkip:(BOOL)offerSkip {
    NSString *message = [NSString stringWithFormat:localize(@"crystall.update.message", nil), newest[@"version"], self.installedVersion];
    NSString *changes = [self changesFrom:newest[@"notes"]];
    if (changes.length) message = [NSString stringWithFormat:@"%@\n\n%@", message, changes];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.update.title", nil)
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.update.sidestore", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"sidestore://"] options:@{} completionHandler:^(BOOL opened) {
            if (!opened) [UIApplication.sharedApplication openURL:[NSURL URLWithString:CUCReleasesURL] options:@{} completionHandler:nil];
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.update.download", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:CUCReleasesURL] options:@{} completionHandler:nil];
    }]];
    if (offerSkip) {
        NSNumber *build = newest[@"build"];
        [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.update.skip", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setInteger:build.integerValue forKey:CUCSkipKey];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.update.later", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:alert on:screen];
}

+ (void)checkAtLaunchFrom:(UIViewController *)screen {
    static BOOL checked;
    if (checked) return;
    checked = YES;
    NSInteger installed = self.installedBuild;
    if (installed == 0) return;
    __weak UIViewController *weakScreen = screen;
    [self fetchNewest:^(NSDictionary *newest, NSString *error) {
        NSInteger build = [newest[@"build"] integerValue];
        UIViewController *screen = weakScreen;
        if (!screen || build <= installed) return;
        if ([NSUserDefaults.standardUserDefaults integerForKey:CUCSkipKey] >= build) return;
        NSLog(@"[Update] Crystall %@ is out, this is %@", newest[@"version"], self.installedVersion);
        [self showWhenFree:newest on:screen tries:20];
    }];
}

// Waits until nothing else (the loading screen, a sign-in) is shown over the launcher
+ (void)showWhenFree:(NSDictionary *)newest on:(UIViewController *)screen tries:(int)tries {
    // Not over the game
    if (!screen.view.window) return;
    if (!screen.presentedViewController) {
        [self showUpdate:newest on:screen offerSkip:YES];
        return;
    }
    if (tries <= 0) return;
    __weak UIViewController *weakScreen = screen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIViewController *screen = weakScreen;
        if (screen) [self showWhenFree:newest on:screen tries:tries - 1];
    });
}

+ (void)checkNowFrom:(UIViewController *)screen {
    NSInteger installed = self.installedBuild;
    [self fetchNewest:^(NSDictionary *newest, NSString *error) {
        NSInteger build = [newest[@"build"] integerValue];
        if (newest && installed > 0 && build > installed) {
            [self showUpdate:newest on:screen offerSkip:NO];
            return;
        }
        NSString *message;
        if (!newest) {
            message = [NSString stringWithFormat:localize(@"crystall.update.failed", nil), error];
        } else if (installed == 0) {
            message = [NSString stringWithFormat:localize(@"crystall.update.unknown", nil), self.installedVersion, newest[@"version"]];
        } else {
            message = [NSString stringWithFormat:localize(@"crystall.update.current", nil), self.installedVersion];
        }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"preference.title.check_updates", nil)
            message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
        [self present:alert on:screen];
    }];
}

@end
