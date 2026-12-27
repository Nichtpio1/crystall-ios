#import <UIKit/UIKit.h>
#import "CrystallClips.h"
#import "CrystallModLink.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "SurfaceViewController.h"
#import "UIKit+hook.h"
#import "utils.h"

BOOL CrystallModTouches;

@interface SurfaceViewController (CrystallModLink)
- (void)updatePreferenceChanges;
- (void)actionOpenCustomControls;
- (void)actionOpenPreferences;
- (void)controllerSetKeyboardShown:(BOOL)shown;
@end

// The mod may change these and nothing else: smallest and largest value, or none for a switch
static NSDictionary<NSString *, NSArray<NSNumber *> *> *CMLRanges(void) {
    static NSDictionary *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @{
            @"video.resolution": @[@25, @150],
            @"video.full_rate": @[],
            @"video.free_fps": @[],
            @"video.performance_hud": @[],
            @"video.silence_other_audio": @[],
            @"control.mouse_speed": @[@25, @300],
            @"control.press_duration": @[@100, @1000],
            @"control.slideable_hotbar": @[],
            @"control.gesture_hotbar": @[],
            @"control.gesture_mouse": @[],
            @"control.disable_haptics": @[],
            @"control.hardware_hide": @[],
            @"control.gyroscope_enable": @[],
            @"control.gyroscope_invert_x_axis": @[],
            @"control.gyroscope_sensitivity": @[@50, @300],
            @"control.controller_look_speed": @[@25, @300],
            @"control.controller_cursor_speed": @[@25, @300],
            @"control.controller_invert_y": @[],
        };
    });
    return all;
}

static SurfaceViewController *CMLGame(void) {
    UIViewController *root = UIWindow.mainWindow.rootViewController;
    return [root isKindOfClass:SurfaceViewController.class] ? (SurfaceViewController *)root : nil;
}

// Only the main thread may look at views. The game's thread never waits for it: it gets what was found the last time
static NSDictionary *CMLScreen(void) {
    static NSDictionary *known;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *view = CMLGame().view;
        if (!view) return;
        UIEdgeInsets safe = view.safeAreaInsets;
        NSDictionary *now = @{
            @"width": @(view.bounds.size.width), @"height": @(view.bounds.size.height),
            @"safe": @[@(safe.left), @(safe.top), @(safe.right), @(safe.bottom)],
            @"fps": @(view.window.screen.maximumFramesPerSecond ?: 60),
        };
        @synchronized (lock) { known = now; }
    });
    @synchronized (lock) { return known ?: @{}; }
}

static NSString *CMLText(NSDictionary *answer) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:answer options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

static NSString *CMLState(void) {
    NSMutableDictionary *values = [NSMutableDictionary new], *ranges = [NSMutableDictionary new];
    [CMLRanges() enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSArray<NSNumber *> *range, BOOL *stop) {
        if (range.count) {
            values[key] = @(getPrefInt(key));
            ranges[key] = range;
        } else values[key] = getPrefBool(key) ? @YES : @NO;
    }];
    NSMutableDictionary *state = [CMLScreen() mutableCopy];
    state[@"device"] = realUIIdiom == UIUserInterfaceIdiomPhone ? @"phone" : @"pad";
    state[@"values"] = values;
    state[@"ranges"] = ranges;
    return CMLText(state);
}

NSString *CrystallModAnswer(NSString *request) {
    NSData *data = [request dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *ask = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![ask isKindOfClass:NSDictionary.class]) return nil;
    if (ask[@"ask"]) return CMLState();

    NSString *key = ask[@"set"];
    if ([key isKindOfClass:NSString.class]) {
        NSArray<NSNumber *> *range = CMLRanges()[key];
        NSNumber *to = ask[@"to"];
        if (!range || ![to isKindOfClass:NSNumber.class]) return nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (range.count) setPrefInt(key, MIN(MAX(to.intValue, range[0].intValue), range[1].intValue));
            else setPrefBool(key, to.boolValue);
            if ([key isEqualToString:@"video.full_rate"]) [CrystallClips rateChanged];
            [CMLGame() updatePreferenceChanges];
        });
        return CMLText(@{@"done": @YES});
    }

    NSString *open = ask[@"open"];
    if ([open isKindOfClass:NSString.class]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SurfaceViewController *game = CMLGame();
            if (!game || game.presentedViewController) return;
            if ([open isEqualToString:@"controls"]) [game actionOpenCustomControls];
            else if ([open isEqualToString:@"settings"]) [game actionOpenPreferences];
            else if ([open isEqualToString:@"clips"]) [CrystallClips openFrom:game];
        });
        return CMLText(@{@"done": @YES});
    }

    if ([ask[@"keyboard"] isKindOfClass:NSNumber.class]) {
        BOOL shown = [ask[@"keyboard"] boolValue];
        dispatch_async(dispatch_get_main_queue(), ^{ [CMLGame() controllerSetKeyboardShown:shown]; });
        return CMLText(@{@"done": @YES});
    }

    if ([ask[@"touch"] isKindOfClass:NSNumber.class]) {
        CrystallModTouches = [ask[@"touch"] boolValue];
        return CMLText(@{@"done": @YES});
    }
    return nil;
}
