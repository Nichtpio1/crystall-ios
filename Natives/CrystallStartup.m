#import "CrystallStartup.h"
#import "CrystallRemux.h"
#import "utils.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <WebKit/WebKit.h>

static NSString *const KindKey = @"crystall.stream.startup", *const FileKey = @"crystall.stream.startup.file";
static const NSTimeInterval LongestVideo = 15;

@interface CrystallStartupWatcher : UIViewController
@property(nonatomic) CrystallStartup *startup;
@end

@interface CrystallStartup ()
@property(nonatomic) CrystallStartupKind kind;
@property(nonatomic) WKWebView *page;
@property(nonatomic) AVAudioPlayer *sound;
@property(nonatomic) AVPlayer *video;
@property(nonatomic) AVPlayerLayer *videoLayer;
@property(nonatomic) UIImageView *picture;
@property(nonatomic) NSURL *file;
@property(nonatomic) NSInteger number; // goes up with every start and end: what was meant for an earlier one does nothing
@property(nonatomic) CFTimeInterval began;
@property(nonatomic) BOOL reached;
@end

@implementation CrystallStartup

+ (NSString *)folder { return [NSString stringWithFormat:@"%s/crystall", getenv("AME_HOME")]; }

+ (NSURL *)ownFile {
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:FileKey];
    if (!name.length) return nil;
    NSString *path = [self.folder stringByAppendingPathComponent:name.lastPathComponent];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ? [NSURL fileURLWithPath:path] : nil;
}

+ (BOOL)hasOwnFile { return self.ownFile != nil; }

+ (CrystallStartupKind)chosenKind {
    NSInteger kind = [NSUserDefaults.standardUserDefaults integerForKey:KindKey];
    return kind >= CrystallStartupController && kind <= CrystallStartupOwn ? kind : CrystallStartupController;
}

+ (instancetype)chosen {
    if (UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsVoiceOverRunning()) return nil;
    CrystallStartupKind kind = self.chosenKind;
    if (kind == CrystallStartupOwn && !self.hasOwnFile) kind = CrystallStartupController;
    return kind == CrystallStartupOff ? nil : [[self alloc] initWithKind:kind];
}

+ (BOOL)isVideo:(NSURL *)file {
    return [[UTType typeWithFilenameExtension:file.pathExtension] conformsToType:UTTypeMovie];
}

- (instancetype)initWithKind:(CrystallStartupKind)kind {
    self = [super initWithFrame:UIScreen.mainScreen.bounds];
    self.kind = kind;
    self.computer = YES;
    self.hidden = YES;
    self.backgroundColor = UIColor.blackColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap)]];
    if (kind == CrystallStartupOwn) {
        self.file = [CrystallStartup ownFile];
        if ([CrystallStartup isVideo:self.file]) {
            self.video = [AVPlayer playerWithURL:self.file];
            self.video.actionAtItemEnd = AVPlayerActionAtItemEndPause; // the last picture stays
            self.video.allowsExternalPlayback = NO;
            self.videoLayer = [AVPlayerLayer playerLayerWithPlayer:self.video];
            self.videoLayer.frame = self.bounds;
            [self.layer addSublayer:self.videoLayer];
        } else {
            self.picture = [[UIImageView alloc] initWithFrame:self.bounds];
            self.picture.contentMode = UIViewContentModeScaleAspectFit;
            self.picture.autoresizingMask = self.autoresizingMask;
            [self addSubview:self.picture];
        }
        return self;
    }
    NSURL *page = [NSBundle.mainBundle URLForResource:kind == CrystallStartupCable ? @"stream-cable" : @"stream-startup" withExtension:@"html"];
    if (!page) return nil;
    self.page = [[WKWebView alloc] initWithFrame:self.bounds configuration:[WKWebViewConfiguration new]];
    self.page.autoresizingMask = self.autoresizingMask;
    self.page.opaque = NO;
    self.page.backgroundColor = self.page.scrollView.backgroundColor = UIColor.clearColor;
    self.page.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.page.userInteractionEnabled = NO;
    [self addSubview:self.page];
    [self.page loadFileURL:page allowingReadAccessToURL:page];
    NSURL *sound = kind == CrystallStartupController ? [NSBundle.mainBundle URLForResource:@"stream-startup" withExtension:@"wav"] : nil;
    if (sound) self.sound = [[AVAudioPlayer alloc] initWithContentsOfURL:sound error:nil];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.videoLayer.frame = self.bounds;
    [CATransaction commit];
}

- (void)tap { if (self.tapped) self.tapped(); }

- (void)after:(NSTimeInterval)wait number:(NSInteger)number do:(void (^)(CrystallStartup *me))what {
    __weak CrystallStartup *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(wait, 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CrystallStartup *me = weakSelf;
        if (me && me.number == number) what(me);
    });
}

- (void)play {
    NSInteger number = ++self.number;
    self.reached = NO;
    self.began = CACurrentMediaTime();
    self.backgroundColor = UIColor.blackColor;
    self.alpha = 0;
    self.hidden = NO;
    [UIView animateWithDuration:0.2 animations:^{ self.alpha = 1; }];
    if (self.page) {
        [self run:number tries:20];
    } else if (self.video) {
        self.video.volume = 1;
        [self.video seekToTime:kCMTimeZero toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
        [self.video play];
        [self after:1.5 number:number do:^(CrystallStartup *me) { // a file that iOS can't play after all
            if (me.video.currentItem.status == AVPlayerItemStatusFailed) [me end];
        }];
    } else {
        // A GIF moves, every picture in its own time; for any other picture this only gives an error back
        __weak CrystallStartup *weakSelf = self;
        self.picture.image = [UIImage imageWithContentsOfFile:self.file.path];
        CGAnimateImageAtURLWithBlock((__bridge CFURLRef)self.file, NULL, ^(size_t index, CGImageRef image, bool *stop) {
            CrystallStartup *me = weakSelf;
            if (!me || me.number > number + 1 || me.hidden) *stop = true;
            else me.picture.image = [UIImage imageWithCGImage:image];
        });
    }
}

- (void)run:(NSInteger)number tries:(int)tries {
    if (self.number != number) return;
    NSString *start = @"play(); 1";
    if (self.kind == CrystallStartupCable) {
        NSDictionary *what = @{@"device": UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone ? @"iphone" : @"ipad",
                               @"stand": @(self.computer), @"words": self.words ?: @""};
        NSData *json = [NSJSONSerialization dataWithJSONObject:what options:0 error:nil];
        start = [NSString stringWithFormat:@"play(%@); 1", [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    }
    __weak CrystallStartup *weakSelf = self;
    [self.page evaluateJavaScript:start completionHandler:^(id result, NSError *error) {
        CrystallStartup *me = weakSelf;
        if (!me || me.number != number) return;
        if (error) { // the page is still loading, or it is not there: then no startup
            if (!tries) [me end];
            else [me after:0.1 number:number do:^(CrystallStartup *me) { [me run:number tries:tries - 1]; }];
            return;
        }
        me.began = CACurrentMediaTime();
        me.sound.currentTime = 0;
        me.sound.volume = 1;
        [me.sound play];
    }];
}

- (void)connected:(NSTimeInterval)wait {
    if (self.hidden || self.reached) return;
    self.reached = YES;
    NSTimeInterval shown = CACurrentMediaTime() - self.began, rest = 3.3 - shown;
    if (self.kind == CrystallStartupCable) {
        // The frame opens onto the stream a bit more than a second after the answer
        [self after:MAX(wait - 1.1, 0) number:self.number do:^(CrystallStartup *me) { [me open]; }];
        return;
    }
    if (self.video) {
        NSTimeInterval length = CMTimeGetSeconds(self.video.currentItem.duration);
        rest = (length > 0 && length < LongestVideo ? length : LongestVideo) - shown;
        if (self.video.currentItem.status == AVPlayerItemStatusFailed) rest = 0;
    }
    [self after:MAX(wait, rest) number:self.number do:^(CrystallStartup *me) { [me end]; }];
}

- (void)open {
    NSInteger number = self.number;
    __weak CrystallStartup *weakSelf = self;
    [self.page evaluateJavaScript:@"linked()" completionHandler:^(id result, NSError *error) {
        CrystallStartup *me = weakSelf;
        if (!me || me.number != number) return;
        if (error) {
            [me end];
            return;
        }
        me.backgroundColor = UIColor.clearColor; // the page is dark by itself, all but the opening
        NSTimeInterval first = [result isKindOfClass:NSNumber.class] ? MAX([result doubleValue], 0) : 0;
        [me after:first + 1.1 number:number do:^(CrystallStartup *me) { if (me.leaving) me.leaving(); }];
        [me after:first + 2.3 number:number do:^(CrystallStartup *me) { [me hide]; }];
    }];
}

- (void)failed {
    if (self.hidden) return;
    if (self.kind != CrystallStartupCable || self.reached) {
        [self end];
        return;
    }
    self.reached = YES;
    [self.page evaluateJavaScript:@"failed()" completionHandler:nil];
    [self after:1.1 number:self.number do:^(CrystallStartup *me) { [me end]; }];
}

- (void)end {
    if (self.hidden) return;
    NSInteger number = ++self.number;
    if (self.leaving) self.leaving();
    [self.sound setVolume:0 fadeDuration:1.2];
    [UIView animateWithDuration:0.6 animations:^{ self.alpha = 0; } completion:^(BOOL finished) {
        if (self.number == number) [self hide];
    }];
    if (self.video) for (int step = 1; step <= 6; step++) [self after:step * 0.1 number:number do:^(CrystallStartup *me) { me.video.volume = 1 - step / 6.0; }];
}

- (void)hide {
    self.hidden = YES;
    [self.page evaluateJavaScript:@"stop()" completionHandler:nil];
    [self.video pause];
    self.picture.image = nil;
    [self after:0.7 number:self.number do:^(CrystallStartup *me) { [me.sound stop]; }];
    if (self.gone) self.gone();
}

#pragma mark One's own

+ (NSString *)useFile:(NSURL *)source {
    NSFileManager *files = NSFileManager.defaultManager;
    [files createDirectoryAtPath:self.folder withIntermediateDirectories:YES attributes:nil error:nil];
    BOOL convert = [CrystallRemux needsRemux:source.pathExtension];
    NSString *extension = convert ? @"mp4" : source.pathExtension.lowercaseString;
    NSString *name = [NSString stringWithFormat:@"startup-%.0f.%@", NSDate.date.timeIntervalSince1970 * 1000, extension.length ? extension : @"jpg"];
    NSURL *target = [NSURL fileURLWithPath:[self.folder stringByAppendingPathComponent:name]];
    BOOL there = convert ? [CrystallRemux remux:source.path to:target.path progress:nil error:nil]
        : [files moveItemAtURL:source toURL:target error:nil] || [files copyItemAtURL:source toURL:target error:nil];
    BOOL good = NO;
    if (there && [self isVideo:target]) {
        AVURLAsset *asset = [AVURLAsset assetWithURL:target];
        good = asset.playable && [asset tracksWithMediaType:AVMediaTypeVideo].count > 0;
    } else if (there) {
        CGImageSourceRef image = CGImageSourceCreateWithURL((__bridge CFURLRef)target, NULL);
        CGImageRef first = image ? CGImageSourceCreateImageAtIndex(image, 0, NULL) : NULL;
        good = first != NULL;
        if (first) CGImageRelease(first);
        if (image) CFRelease(image);
    }
    if (!good) {
        [files removeItemAtURL:target error:nil];
        return localize(@"crystall.steam.startup.failed", nil);
    }
    [NSUserDefaults.standardUserDefaults setObject:name forKey:FileKey];
    // Only one file is kept
    for (NSString *old in [files contentsOfDirectoryAtPath:self.folder error:nil]) {
        if ([old hasPrefix:@"startup-"] && ![old isEqualToString:name]) [files removeItemAtPath:[self.folder stringByAppendingPathComponent:old] error:nil];
    }
    return nil;
}

#pragma mark Without a stream

+ (void)watchOn:(UIViewController *)presenter {
    CrystallStartupKind kind = self.chosenKind;
    if (kind == CrystallStartupOff || (kind == CrystallStartupOwn && !self.hasOwnFile)) return;
    CrystallStartupWatcher *watcher = [CrystallStartupWatcher new];
    watcher.startup = [[self alloc] initWithKind:kind];
    watcher.startup.words = [NSString stringWithFormat:localize(@"crystall.stream.connecting", nil), @"PC"];
    // What is below it shows through the opening
    watcher.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [presenter presentViewController:watcher animated:NO completion:nil];
}

@end

@implementation CrystallStartupWatcher

- (void)viewDidLoad {
    [super viewDidLoad];
    self.startup.frame = self.view.bounds;
    [self.view addSubview:self.startup];
    __weak CrystallStartupWatcher *weakSelf = self;
    self.startup.gone = ^{ [weakSelf dismissViewControllerAnimated:NO completion:nil]; };
    self.startup.tapped = ^{ [weakSelf.startup end]; };
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.startup.hidden) return;
    [self.startup play];
    __weak CrystallStartupWatcher *weakSelf = self;
    // The controller and a picture stand still for a moment, the cable knocks once
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf.startup connected:2.2]; });
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

@end
