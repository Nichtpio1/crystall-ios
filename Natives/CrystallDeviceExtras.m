#import "CrystallDeviceExtras.h"
#import "CrystallQuickInstall.h"
#import "SurfaceViewController.h"
#import "input/ControllerInput.h"
#import "utils.h"

@interface CrystallDropHandler : NSObject<UIDropInteractionDelegate>
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic) UIView *highlight;
@end

static CrystallDropHandler *dropHandler;
static BOOL warnedBeforePlay;

@implementation CrystallDeviceExtras

#pragma mark - Toast

+ (void)toast:(NSString *)text in:(UIView *)view {
    if (!view || text.length == 0) return;
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithRed:0.33 green:0.17 blue:0.5 alpha:0.94];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    label.layer.cornerRadius = 16;
    label.layer.masksToBounds = YES;
    label.userInteractionEnabled = NO;
    CGFloat width = MIN(view.bounds.size.width - 40, 560);
    CGSize size = [label sizeThatFits:CGSizeMake(width - 32, CGFLOAT_MAX)];
    CGFloat w = MIN(width, size.width + 36);
    label.frame = CGRectMake((view.bounds.size.width - w) / 2, view.safeAreaInsets.top + 14, w, size.height + 20);
    label.alpha = 0;
    label.transform = CGAffineTransformMakeTranslation(0, -24);
    label.layer.zPosition = 10000;
    [view addSubview:label];
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0.4 options:0 animations:^{
        label.alpha = 1;
        label.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.4 delay:3.2 options:0 animations:^{
            label.alpha = 0;
            label.transform = CGAffineTransformMakeTranslation(0, -16);
        } completion:^(BOOL done) {
            [label removeFromSuperview];
        }];
    }];
}

#pragma mark - Drop files onto the launcher

+ (void)installDropTargetOn:(UIViewController *)viewController {
    if (!dropHandler) dropHandler = [CrystallDropHandler new];
    dropHandler.owner = viewController;
    for (id<UIInteraction> interaction in viewController.view.interactions) {
        if ([interaction isKindOfClass:UIDropInteraction.class]) return;
    }
    [viewController.view addInteraction:[[UIDropInteraction alloc] initWithDelegate:dropHandler]];
}

#pragma mark - Before playing

+ (void)confirmPlayFrom:(UIViewController *)presenter play:(void (^)(void))play {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    BOOL hot = info.thermalState >= NSProcessInfoThermalStateSerious;
    BOOL lowPower = info.lowPowerModeEnabled;
    if (warnedBeforePlay || (!hot && !lowPower) || !presenter) {
        play();
        return;
    }
    warnedBeforePlay = YES;
    NSString *message = hot ? localize(@"crystall.device.hot_message", nil) : localize(@"crystall.device.low_power_message", nil);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(hot ? @"crystall.device.hot_title" : @"crystall.device.low_power_title", nil)
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *go = [UIAlertAction actionWithTitle:localize(@"crystall.device.play_anyway", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        play();
    }];
    [alert addAction:go];
    alert.preferredAction = go;
    [presenter presentViewController:alert animated:YES completion:nil];
}

#pragma mark - While the game runs

+ (void)startGameWatchIn:(SurfaceViewController *)surface {
    static BOOL started;
    if (started) return;
    started = YES;
    __weak SurfaceViewController *weakSurface = surface;
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    __block int lastBatteryWarning = 100;
    void (^checkBattery)(void) = ^{
        UIDevice *device = UIDevice.currentDevice;
        if (device.batteryLevel < 0) return;
        int percent = (int)lroundf(device.batteryLevel * 100);
        BOOL charging = device.batteryState == UIDeviceBatteryStateCharging || device.batteryState == UIDeviceBatteryStateFull;
        if (charging) {
            lastBatteryWarning = 100;
            return;
        }
        // Once at 20 %, 10 % and 5 %
        int step = percent <= 5 ? 5 : percent <= 10 ? 10 : percent <= 20 ? 20 : 100;
        if (step < lastBatteryWarning) {
            lastBatteryWarning = step;
            [ControllerInput showToast:[NSString stringWithFormat:localize(@"crystall.device.battery_low", nil), percent]
                in:weakSurface seconds:5];
        }
    };
    [NSNotificationCenter.defaultCenter addObserverForName:UIDeviceBatteryLevelDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { checkBattery(); }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIDeviceBatteryStateDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { checkBattery(); }];
    checkBattery();

    __block NSProcessInfoThermalState lastThermal = NSProcessInfo.processInfo.thermalState;
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        NSProcessInfoThermalState now = NSProcessInfo.processInfo.thermalState;
        if (now >= NSProcessInfoThermalStateSerious && lastThermal < NSProcessInfoThermalStateSerious) {
            [ControllerInput showToast:localize(@"crystall.device.hot_ingame", nil) in:weakSurface seconds:6];
        }
        lastThermal = now;
    }];
}

@end

@implementation CrystallDropHandler

static NSArray<NSString *> *acceptedTypes(void) {
    return @[@"public.zip-archive", @"com.sun.java-archive", @"public.data"];
}

static NSString *kindForName(NSString *name) {
    NSString *ext = name.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"jar"]) return @"mods";
    if ([ext isEqualToString:@"zip"]) return @"zip";
    return nil;
}

- (BOOL)dropInteraction:(UIDropInteraction *)interaction canHandleSession:(id<UIDropSession>)session {
    return [session hasItemsConformingToTypeIdentifiers:acceptedTypes()];
}

- (UIDropProposal *)dropInteraction:(UIDropInteraction *)interaction sessionDidUpdate:(id<UIDropSession>)session {
    [self showHighlight:YES in:interaction.view];
    return [[UIDropProposal alloc] initWithDropOperation:UIDropOperationCopy];
}

- (void)dropInteraction:(UIDropInteraction *)interaction sessionDidExit:(id<UIDropSession>)session {
    [self showHighlight:NO in:interaction.view];
}

- (void)dropInteraction:(UIDropInteraction *)interaction sessionDidEnd:(id<UIDropSession>)session {
    [self showHighlight:NO in:interaction.view];
}

- (void)showHighlight:(BOOL)show in:(UIView *)view {
    if (show && !self.highlight) {
        UIView *box = [[UIView alloc] initWithFrame:CGRectInset(view.bounds, 10, 10)];
        box.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        box.userInteractionEnabled = NO;
        box.layer.cornerRadius = 22;
        box.layer.borderWidth = 3;
        box.layer.borderColor = [UIColor colorWithRed:0.79 green:0.6 blue:0.95 alpha:1].CGColor;
        box.backgroundColor = [UIColor colorWithRed:0.55 green:0.27 blue:0.78 alpha:0.12];
        box.layer.zPosition = 9000;
        UILabel *label = [UILabel new];
        label.text = localize(@"crystall.drop.hint", nil);
        label.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
        label.textColor = UIColor.labelColor;
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.frame = CGRectInset(box.bounds, 30, 30);
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [box addSubview:label];
        box.alpha = 0;
        [view addSubview:box];
        self.highlight = box;
        [UIView animateWithDuration:0.2 animations:^{ box.alpha = 1; }];
    } else if (!show && self.highlight) {
        UIView *box = self.highlight;
        self.highlight = nil;
        [UIView animateWithDuration:0.2 animations:^{ box.alpha = 0; } completion:^(BOOL done) { [box removeFromSuperview]; }];
    }
}

- (void)dropInteraction:(UIDropInteraction *)interaction performDrop:(id<UIDropSession>)session {
    [self showHighlight:NO in:interaction.view];
    NSString *gameDir = [CrystallQuickInstall gameFolder];
    for (UIDragItem *item in session.items) {
        NSItemProvider *provider = item.itemProvider;
        NSString *name = provider.suggestedName ?: @"";
        NSString *type = nil;
        for (NSString *t in acceptedTypes()) {
            if ([provider hasItemConformingToTypeIdentifier:t]) { type = t; break; }
        }
        if (!type) continue;
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
            // The file only exists during this call: copy it now
            NSString *fileName = name.length ? name : url.lastPathComponent;
            if (fileName.pathExtension.length == 0 && url.pathExtension.length) {
                fileName = [fileName stringByAppendingPathExtension:url.pathExtension];
            }
            fileName = [fileName stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
            NSString *kind = kindForName(fileName);
            NSString *temp = nil;
            if (url && kind && ![fileName hasPrefix:@"."]) {
                temp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:fileName.pathExtension]];
                if (![NSFileManager.defaultManager copyItemAtPath:url.path toPath:temp error:nil]) temp = nil;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!temp) {
                    [CrystallDeviceExtras toast:[NSString stringWithFormat:localize(@"crystall.drop.unknown", nil), fileName ?: @"?"] in:self.owner.view];
                    return;
                }
                if ([kind isEqualToString:@"mods"]) {
                    [self place:temp named:fileName folder:[gameDir stringByAppendingPathComponent:@"mods"] label:localize(@"crystall.drop.mods", nil)];
                } else {
                    [self askWhereZip:temp named:fileName gameDir:gameDir];
                }
            });
        }];
    }
}

- (void)askWhereZip:(NSString *)temp named:(NSString *)fileName gameDir:(NSString *)gameDir {
    UIViewController *owner = self.owner;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:fileName
        message:localize(@"crystall.drop.zip_question", nil) preferredStyle:UIAlertControllerStyleAlert];
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"crystall.drop.resourcepacks", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self place:temp named:fileName folder:[gameDir stringByAppendingPathComponent:@"resourcepacks"] label:localize(@"crystall.drop.resourcepacks", nil)];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"crystall.drop.shaderpacks", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self place:temp named:fileName folder:[gameDir stringByAppendingPathComponent:@"shaderpacks"] label:localize(@"crystall.drop.shaderpacks", nil)];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [NSFileManager.defaultManager removeItemAtPath:temp error:nil];
    }]];
    UIViewController *top = owner;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:sheet animated:YES completion:nil];
}

- (void)place:(NSString *)temp named:(NSString *)fileName folder:(NSString *)folder label:(NSString *)label {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target = [folder stringByAppendingPathComponent:fileName];
    [fm removeItemAtPath:target error:nil];
    NSError *error = nil;
    BOOL ok = [fm moveItemAtPath:temp toPath:target error:&error];
    if (!ok) [fm removeItemAtPath:temp error:nil];
    NSString *text = ok ? [NSString stringWithFormat:localize(@"crystall.drop.added", nil), fileName, label]
                        : (error.localizedDescription ?: fileName);
    [CrystallDeviceExtras toast:text in:self.owner.view];
    if (ok && CrystallQuickInstall.changed) CrystallQuickInstall.changed();
}

@end
