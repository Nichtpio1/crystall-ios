#import <ReplayKit/ReplayKit.h>
#import "CrystallClipBuffer.h"
#import "CrystallClips.h"
#import "LauncherPreferences.h"
#import "utils.h"

static NSString *const CKOn = @"crystall.clips.on";
static CrystallClipBuffer *clips;
static __weak UIViewController *screen;
static BOOL holding; // recording only for the screen's speed, see holdRate

@implementation CrystallClips

+ (void)say:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *view = screen.view;
        if (!view) return;
        UILabel *label = [UILabel new];
        label.text = text;
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        UIView *box = [UIView new];
        box.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
        box.layer.cornerRadius = 14;
        box.userInteractionEnabled = NO;
        box.translatesAutoresizingMaskIntoConstraints = label.translatesAutoresizingMaskIntoConstraints = NO;
        [box addSubview:label];
        [view addSubview:box];
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:18], [label.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-18],
            [label.topAnchor constraintEqualToAnchor:box.topAnchor constant:11], [label.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-11],
            [box.centerXAnchor constraintEqualToAnchor:view.centerXAnchor], [box.topAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.topAnchor constant:14],
            [box.widthAnchor constraintLessThanOrEqualToAnchor:view.widthAnchor multiplier:0.8],
        ]];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
        [UIView animateWithDuration:0.4 delay:2.6 options:0 animations:^{ box.alpha = 0; } completion:^(BOOL finished) { [box removeFromSuperview]; }];
    });
}

// The buffer's clock is the one of the device
static CMTime CKNow(void) { return CMClockGetTime(CMClockGetHostTimeClock()); }

// ReplayKit may hand over the picture lying on its side, with a note which way
static CGAffineTransform CKTurn(CMSampleBufferRef buffer, BOOL wide) {
    CMVideoDimensions size = CMVideoFormatDescriptionGetDimensions(CMSampleBufferGetFormatDescription(buffer));
    if ((size.width > size.height) == wide) return CGAffineTransformIdentity;
    NSNumber *note = (__bridge NSNumber *)CMGetAttachment(buffer, (__bridge CFStringRef)RPVideoSampleOrientationKey, NULL);
    switch (note.unsignedIntValue) {
        case kCGImagePropertyOrientationRight: return CGAffineTransformMakeRotation(M_PI_2);
        case kCGImagePropertyOrientationLeft: return CGAffineTransformMakeRotation(-M_PI_2);
        default: return CGAffineTransformIdentity;
    }
}

// A warm device: iOS lets the screen run at 40 Hz instead of 60, and no game is faster than the screen. As long as
// something records the screen it stays at 60. So the screen is recorded, and every picture is thrown away at once.
+ (void)holdRate {
    RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
    if (clips || holding || !screen || !getPrefBool(@"video.full_rate") || !recorder.available) return;
    holding = YES;
    recorder.microphoneEnabled = NO;
    recorder.cameraEnabled = NO;
    [recorder startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {} completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"[Clips] Full frame rate: %@", error ?: @"on");
            if (!error) return;
            holding = NO;
            if (error.code == RPRecordingErrorUserDeclined) setPrefBool(@"video.full_rate", NO);
        });
    }];
}

+ (void)rateChanged {
    if (getPrefBool(@"video.full_rate")) {
        [self holdRate];
        return;
    }
    if (!holding) return;
    holding = NO;
    [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:nil];
}

+ (void)start {
    if (clips) return;
    RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
    if (holding) {
        holding = NO;
        [recorder stopCaptureWithHandler:^(NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ [self start]; }); }];
        return;
    }
    if (!recorder.available) {
        [self say:localize(@"crystall.clips.busy", nil)];
        return;
    }
    recorder.microphoneEnabled = NO;
    recorder.cameraEnabled = NO;
    CrystallClipBuffer *buffer = clips = [[CrystallClipBuffer alloc] initWithSeconds:30];
    CGSize size = screen.view.bounds.size;
    BOOL wide = size.width > size.height;
    __block BOOL first = YES;
    [recorder startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {
        if (error) return;
        if (type == RPSampleBufferTypeVideo) {
            if (first) {
                first = NO;
                buffer.turn = CKTurn(sample, wide);
            }
            [buffer addVideo:sample];
        } else if (type == RPSampleBufferTypeAudioApp) [buffer addAudio:sample];
    } completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!error) {
                NSLog(@"[Clips] On");
                [self say:localize(@"crystall.clips.started", nil)];
                return;
            }
            NSLog(@"[Clips] Did not start: %@", error);
            if (clips == buffer) clips = nil;
            // Not allowed: do not ask again at every start
            if (error.code == RPRecordingErrorUserDeclined) [NSUserDefaults.standardUserDefaults setBool:NO forKey:CKOn];
            else [self say:error.localizedDescription];
        });
    }];
}

+ (void)stop {
    CrystallClipBuffer *buffer = clips;
    clips = nil;
    [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ [self holdRate]; }); }];
    [buffer stop];
    [self say:localize(@"crystall.clips.stopped", nil)];
}

+ (void)gameAppears:(UIViewController *)game {
    screen = game;
    BOOL on = [NSUserDefaults.standardUserDefaults boolForKey:CKOn];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ on ? [self start] : [self holdRate]; });
    // iOS ends it when one leaves the app
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (!holding || RPScreenRecorder.sharedRecorder.recording) return;
        holding = NO;
        [self holdRate];
    }];
}

+ (void)openFrom:(UIViewController *)game {
    screen = game;
    // What happens from here on is the menu, not the game
    CMTime moment = CKNow();
    BOOL on = clips != nil;
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:localize(@"crystall.clips", nil) message:localize(on ? @"crystall.clips.on_text" : @"crystall.clips.off_text", nil) preferredStyle:UIAlertControllerStyleAlert];
    if (on) {
        UIAlertAction *save = [UIAlertAction actionWithTitle:localize(@"crystall.clips.save", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [self save:moment]; }];
        [ask addAction:save];
        [ask addAction:[UIAlertAction actionWithTitle:localize(@"crystall.clips.turn_off", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setBool:NO forKey:CKOn];
            [self stop];
        }]];
        ask.preferredAction = save;
    } else {
        UIAlertAction *start = [UIAlertAction actionWithTitle:localize(@"crystall.clips.turn_on", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:CKOn];
            [self start];
        }];
        [ask addAction:start];
        ask.preferredAction = start;
    }
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"files.cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [game presentViewController:ask animated:YES completion:nil];
}

+ (void)save:(CMTime)moment {
    [self say:localize(@"crystall.clips.saving", nil)];
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"yyyy-MM-dd HH.mm.ss";
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"Crystall %@.mp4", [format stringFromDate:NSDate.date]]]];
    [clips saveUntil:moment to:file done:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                NSLog(@"[Clips] Not saved: %@", error);
                BOOL early = [error.domain isEqualToString:@"CrystallClips"] && [error.localizedDescription isEqualToString:@"nothing"];
                [self say:early ? localize(@"crystall.clips.early", nil) : error.localizedDescription];
            } else UISaveVideoAtPathToSavedPhotosAlbum(file.path, self, @selector(video:didFinishSavingWithError:contextInfo:), NULL);
        });
    }];
}

+ (void)video:(NSString *)path didFinishSavingWithError:(NSError *)error contextInfo:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!error) {
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            [self say:localize(@"crystall.clips.saved", nil)];
            return;
        }
        // Photos may be forbidden: hand the file over instead
        NSLog(@"[Clips] Photos did not take it: %@", error);
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        UIView *view = screen.view;
        share.popoverPresentationController.sourceView = view;
        share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds), 1, 1);
        share.popoverPresentationController.permittedArrowDirections = 0;
        share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *problem) { [NSFileManager.defaultManager removeItemAtPath:path error:nil]; };
        [screen presentViewController:share animated:YES completion:nil];
    });
}

@end
