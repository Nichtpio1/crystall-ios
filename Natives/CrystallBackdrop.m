#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import "CrystallBackdrop.h"
#import "CrystallSnow.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"

NSString *const CrystallBackdropChangedNotification = @"CrystallBackdropChanged";

// Same place Home keeps it: {kind: image|video, file: name in AME_HOME/crystall} or {kind, url}
static NSString *const CBKey = @"crystall.homeBackground";
NSString *const CrystallBackdropMutedKey = @"crystall.homeBackgroundMuted";

static const void *CBOriginalColorKey = &CBOriginalColorKey;
static const void *CBOriginalStyleKey = &CBOriginalStyleKey;

@interface CrystallBackdropView : UIView
@property(nonatomic) UIImageView *imageView;
@property(nonatomic) AVQueuePlayer *player;
@property(nonatomic) AVPlayerLooper *looper;
@property(nonatomic) AVPlayerLayer *playerLayer;
@property(nonatomic) CAGradientLayer *dim;
@property(nonatomic, copy) NSString *loadedKey;
@property(nonatomic) BOOL failed; // the picture did not load, the next refresh tries again
// A live wallpaper: wallpaper.html from the app, drawn on the GPU
@property(nonatomic) WKWebView *live;
@property(nonatomic) BOOL livePlaying;
// What the sound was set up for last: nil not yet, @YES a silent video
@property(nonatomic) NSNumber *silent;
@end

@implementation CrystallBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.blackColor;
    self.clipsToBounds = YES;
    _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
    _imageView.contentMode = UIViewContentModeScaleAspectFill;
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_imageView];
    // Darker towards the bottom, like Home, so text stays readable
    _dim = [CAGradientLayer layer];
    _dim.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.25].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor];
    [self.layer addSublayer:_dim];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.playerLayer.frame = self.bounds;
    self.dim.frame = self.bounds;
    [CATransaction commit];
}

// iOS stops the video or music of other apps as soon as this app plays a video, even a muted one.
// Only the "ambient" kind of sound leaves them alone. With its sound on, the video takes over as before.
- (void)startPlaying {
    BOOL muted = [NSUserDefaults.standardUserDefaults boolForKey:CrystallBackdropMutedKey];
    self.player.muted = muted;
    if (self.player.rate != 0 && self.silent && self.silent.boolValue == muted) return;
    AVAudioSession *session = AVAudioSession.sharedInstance;
    AVAudioSessionCategory category = muted ? AVAudioSessionCategoryAmbient : AVAudioSessionCategorySoloAmbient;
    if (![session.category isEqualToString:category]) {
        [self.player pause];
        if (muted && self.silent) {
            // Its sound was just turned off: whatever it interrupted may go on
            [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
        }
        [session setCategory:category error:nil];
    }
    self.silent = @(muted);
    [self.player play];
}

- (void)clear {
    [self.live removeFromSuperview];
    self.live = nil;
    self.livePlaying = NO;
    [self.player pause];
    [self.playerLayer removeFromSuperlayer];
    self.looper = nil;
    self.player = nil;
    self.playerLayer = nil;
    self.imageView.image = nil;
}

- (void)showSaved:(NSDictionary *)saved {
    NSString *kind = saved[@"kind"];
    NSURL *url = nil;
    if ([saved[@"file"] isKindOfClass:NSString.class]) {
        url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%s/crystall/%@", getenv("AME_HOME"), [saved[@"file"] lastPathComponent]]];
    } else if ([saved[@"url"] isKindOfClass:NSString.class]) {
        url = [NSURL URLWithString:saved[@"url"]];
    }
    NSString *key = [NSString stringWithFormat:@"%@|%@", kind, url.absoluteString];
    if ([key isEqualToString:self.loadedKey] && !self.failed) return;
    self.loadedKey = key;
    self.failed = NO;
    [self clear];
    [self setDimTop:0.25 bottom:0.55];
    if (!url) return;

    if ([kind isEqualToString:@"video"]) {
        AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
        self.player = [AVQueuePlayer queuePlayerWithItems:@[]];
        self.player.preventsDisplaySleepDuringVideoPlayback = NO;
        self.looper = [AVPlayerLooper playerLooperWithPlayer:self.player templateItem:item];
        self.playerLayer = [AVPlayerLayer playerLayerWithPlayer:self.player];
        self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        self.playerLayer.frame = self.bounds;
        [self.layer insertSublayer:self.playerLayer above:self.imageView.layer];
        [self startPlaying];
        return;
    }
    __weak CrystallBackdropView *weakSelf = self;
    void (^show)(NSData *) = ^(NSData *data) {
        UIImage *image = [CrystallBackdropView imageFromData:data];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![weakSelf.loadedKey isEqualToString:key]) return;
            weakSelf.imageView.image = image;
            weakSelf.failed = image == nil;
        });
    };
    if (url.isFileURL) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ show([NSData dataWithContentsOfURL:url]); });
    } else {
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) { show(data); }] resume];
    }
}

- (void)setDimTop:(CGFloat)top bottom:(CGFloat)bottom {
    self.dim.colors = @[(id)[UIColor colorWithWhite:0 alpha:top].CGColor, (id)[UIColor colorWithWhite:0 alpha:bottom].CGColor];
}

- (void)showLive:(NSString *)name {
    NSString *key = [@"live|" stringByAppendingString:name];
    if ([key isEqualToString:self.loadedKey] && self.live) return;
    self.loadedKey = key;
    [self clear];
    NSURL *file = [NSBundle.mainBundle URLForResource:@"wallpaper" withExtension:@"html"];
    if (!file) return;
    NSURLComponents *url = [NSURLComponents componentsWithURL:file resolvingAgainstBaseURL:NO];
    url.query = [@"w=" stringByAppendingString:name];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.suppressesIncrementalRendering = YES;
    self.live = [[WKWebView alloc] initWithFrame:self.bounds configuration:config];
    self.live.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.live.userInteractionEnabled = NO;
    self.live.opaque = NO;
    self.live.backgroundColor = UIColor.blackColor;
    self.live.scrollView.scrollEnabled = NO;
    self.live.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self insertSubview:self.live aboveSubview:self.imageView];
    [self.live loadFileURL:url.URL allowingReadAccessToURL:file.URLByDeletingLastPathComponent];
    self.livePlaying = YES;
    // The moving pictures are brighter than a photo: a lighter veil keeps them alive
    [self setDimTop:0.08 bottom:0.4];
}

// Pictures, and GIFs as moving pictures
+ (UIImage *)imageFromData:(NSData *)data {
    if (data.length == 0) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return [UIImage imageWithData:data];
    size_t count = CGImageSourceGetCount(source);
    UIImage *result = nil;
    if (count > 1) {
        NSMutableArray *frames = [NSMutableArray new];
        double total = 0;
        // Every frame stays unpacked in memory: at most 120 of them and about 250 MB altogether
        size_t step = (count + 119) / 120, kept = (count + step - 1) / step;
        NSInteger side = MIN(1400, (NSInteger)(1.33 * sqrt(250e6 / 4 / kept)));
        NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @(side)};
        for (size_t i = 0; i < count; i++) {
            if (i % step == 0) {
                CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)options);
                if (frame) {
                    [frames addObject:[UIImage imageWithCGImage:frame]];
                    CGImageRelease(frame);
                }
            }
            NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
            NSDictionary *gif = props[(id)kCGImagePropertyGIFDictionary];
            double delay = [gif[(id)kCGImagePropertyGIFUnclampedDelayTime] doubleValue] ?: [gif[(id)kCGImagePropertyGIFDelayTime] doubleValue];
            total += delay > 0.01 ? delay : 0.1;
        }
        if (frames.count) result = [UIImage animatedImageWithImages:frames duration:total];
    }
    CFRelease(source);
    return result ?: [UIImage imageWithData:data];
}

// shown: the picture is visible; playing: a video runs (and is heard, unless muted in the background menu)
- (void)setShown:(BOOL)shown playing:(BOOL)playing {
    self.hidden = !shown;
    if (self.live && self.livePlaying != (shown && playing)) {
        self.livePlaying = shown && playing;
        [self.live evaluateJavaScript:self.livePlaying ? @"window.wallpaper && wallpaper.resume()" : @"window.wallpaper && wallpaper.pause()" completionHandler:nil];
    }
    if (!self.player) return;
    if (playing) [self startPlaying];
    else if (self.player.rate != 0) [self.player pause];
}

@end

#pragma mark -

@interface CrystallBackdrop ()
@property(nonatomic, weak) UIViewController *split;
@property(nonatomic) CrystallBackdropView *view;
@property(nonatomic) CrystallSnowView *snow;
@property(nonatomic) NSString *snowEvent;
@property(nonatomic) NSTimer *timer;
@property(nonatomic) NSHashTable<UIView *> *changed;
@property(nonatomic) BOOL active;
@end

static CrystallBackdrop *shared;

@implementation CrystallBackdrop

+ (NSString *)chosenWallpaper {
    id name = getPrefObject(@"general.wallpaper");
    return [@[@"aurora", @"nebula", @"silk", @"overworld", @"winter"] containsObject:name] ? name : nil;
}

+ (NSString *)liveWallpaper {
    NSString *chosen = self.chosenWallpaper;
    if (chosen || !CrystallSnowView.event) return chosen;
    return [[NSUserDefaults.standardUserDefaults dictionaryForKey:CBKey][@"kind"] isKindOfClass:NSString.class] ? nil : CrystallSnowView.scene;
}

// What falls at an event (snow, hearts, leaves) lies over every page of the launcher; it is gone behind a game
- (void)updateSnow:(BOOL)shown {
    UIView *over = self.split.view;
    NSString *event = CrystallSnowView.event;
    if (!shown || !event || !over) {
        [self.snow removeFromSuperview];
        self.snow = nil;
        return;
    }
    if (self.snow.superview != over || ![self.snowEvent isEqualToString:event]) {
        self.snowEvent = event;
        [self.snow removeFromSuperview];
        self.snow = [[CrystallSnowView alloc] initWithFrame:over.bounds];
        [over addSubview:self.snow];
    }
    if (over.subviews.lastObject != self.snow) [over bringSubviewToFront:self.snow];
}

+ (BOOL)isShown { return shared.active; }

+ (void)pageComing:(UIViewController *)page {
    if (shared.active) [shared makeSeeThrough:page];
}

+ (void)installIn:(UIViewController *)split {
    if (!shared) {
        shared = [CrystallBackdrop new];
        shared.changed = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserver:shared selector:@selector(refresh) name:CrystallBackdropChangedNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:shared selector:@selector(refresh) name:CrystallHomeNeedsRefreshNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:shared selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    shared.split = split;
    if (shared.view.superview != split.view) {
        [shared.view removeFromSuperview];
        shared.view = [[CrystallBackdropView alloc] initWithFrame:split.view.bounds];
        shared.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [split.view insertSubview:shared.view atIndex:0];
    }
    [shared refresh];
}

- (void)refresh {
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:CBKey];
    NSString *live = CrystallBackdrop.liveWallpaper;
    BOOL active = (live || [saved[@"kind"] isKindOfClass:NSString.class]) && self.split.view.window != nil;
    if (active) {
        if (live) [self.view showLive:live]; else [self.view showSaved:saved];
    }
    if (active == self.active) {
        if (active) [self tick];
        return;
    }
    self.active = active;
    self.view.hidden = !active;
    [self.timer invalidate];
    self.timer = nil;
    UIViewController *split = self.split;
    if (active) {
        // The launcher turns dark and glassy over a picture, like Home, whatever the system look
        if (!objc_getAssociatedObject(split, CBOriginalStyleKey)) {
            objc_setAssociatedObject(split, CBOriginalStyleKey, @(split.overrideUserInterfaceStyle), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        split.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        __weak CrystallBackdrop *weakSelf = self;
        self.timer = [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:YES block:^(NSTimer *t) { [weakSelf tick]; }];
        [self tick];
    } else {
        [self updateSnow:NO];
        [self.view clear];
        self.view.loadedKey = nil;
        NSNumber *style = objc_getAssociatedObject(split, CBOriginalStyleKey);
        split.overrideUserInterfaceStyle = style ? style.integerValue : UIUserInterfaceStyleUnspecified;
        objc_setAssociatedObject(split, CBOriginalStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self restoreAll];
    }
}

// Makes a view see-through, remembering its own colour for later
- (void)clearBackgroundOf:(UIView *)view {
    if (!view) return;
    if (![self.changed containsObject:view]) {
        objc_setAssociatedObject(view, CBOriginalColorKey, view.backgroundColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self.changed addObject:view];
    }
    if (view.backgroundColor != UIColor.clearColor) view.backgroundColor = UIColor.clearColor;
}

- (void)glassCell:(UITableViewCell *)cell {
    if (![self.changed containsObject:cell]) {
        objc_setAssociatedObject(cell, CBOriginalColorKey, @"glass", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self.changed addObject:cell];
    }
    UIColor *glass = [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:0.66];
    UIBackgroundConfiguration *background = cell.backgroundConfiguration;
    if (background) {
        if (![background.backgroundColor isEqual:glass] || background.visualEffect == nil) {
            background.backgroundColor = glass;
            background.visualEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            cell.backgroundConfiguration = background;
        }
    } else if (![cell.backgroundColor isEqual:glass]) {
        cell.backgroundColor = glass;
    }
}

- (void)makeSeeThrough:(UIViewController *)vc {
    if (!vc) return;
    if ([vc isKindOfClass:LauncherNewsViewController.class]) {
        // Home's page lets the background through itself: only its view needs clearing
        [self clearBackgroundOf:vc.view];
        return;
    }
    [self clearBackgroundOf:vc.view];
    UITableView *table = [vc isKindOfClass:UITableViewController.class] ? ((UITableViewController *)vc).tableView : nil;
    if (!table) {
        for (UIView *sub in vc.view.subviews) if ([sub isKindOfClass:UITableView.class]) { table = (UITableView *)sub; break; }
    }
    if (table) {
        [self clearBackgroundOf:table];
        table.backgroundView = nil;
        // Grouped lists get glass rows; plain ones (the sidebar) just float over the picture
        if (table.style != UITableViewStylePlain) {
            NSString *event = CrystallSnowView.event;
            for (UITableViewCell *cell in table.visibleCells) {
                [self glassCell:cell];
                [CrystallSnowView decorate:cell for:[table indexPathForCell:cell].row == 0 ? event : nil];
            }
        } else {
            for (UITableViewCell *cell in table.visibleCells) [self clearBackgroundOf:cell];
        }
    }
    for (UIView *sub in vc.view.subviews) {
        if ([sub isKindOfClass:WKWebView.class]) {
            WKWebView *web = (WKWebView *)sub;
            web.opaque = NO;
            [self clearBackgroundOf:web];
            [self clearBackgroundOf:web.scrollView];
            [web evaluateJavaScript:[@"document.documentElement.classList.add('seethrough'); " stringByAppendingString:CrystallSnowView.script] completionHandler:nil];
        }
    }
}

// A game's screen lies over the launcher (it is there from the first moment, the launcher leaves a little later)
- (BOOL)covered {
    UIViewController *top = self.split.view.window.rootViewController;
    while ((top = top.presentedViewController)) {
        if (top.modalPresentationStyle == UIModalPresentationFullScreen && !top.isBeingDismissed) return YES;
    }
    return NO;
}

- (void)tick {
    UIViewController *split = self.split;
    if (!self.active) return;
    // While a game runs the launcher is gone: the video and its sound stop, and a live
    // wallpaper is let go entirely, so the game gets its memory and graphics power
    if (!split.view.window || self.covered) {
        // Behind a game nothing of it is needed, and the game needs the memory
        if (self.view.loadedKey && (self.view.live || !split.view.window)) { [self.view clear]; self.view.loadedKey = nil; }
        [self.view setShown:NO playing:NO];
        [self updateSnow:NO];
        return;
    }
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
        [self.view setShown:NO playing:NO];
        [self updateSnow:NO];
        return;
    }
    NSString *live = CrystallBackdrop.liveWallpaper;
    if (live) [self.view showLive:live];
    else if (!self.view.loadedKey) [self.view showSaved:[NSUserDefaults.standardUserDefaults dictionaryForKey:CBKey]];
    NSArray *columns = [split valueForKey:@"viewControllers"];
    // Shown behind every page, Home too (its page lets it through)
    [self.view setShown:YES playing:YES];
    for (UINavigationController *nav in columns) {
        if (![nav isKindOfClass:UINavigationController.class]) continue;
        [self clearBackgroundOf:nav.view];
        [self makeSeeThrough:nav.topViewController];
    }
    [split.view sendSubviewToBack:self.view];
    [self updateSnow:YES];
}

- (void)restoreAll {
    for (UIView *view in self.changed.allObjects) {
        id original = objc_getAssociatedObject(view, CBOriginalColorKey);
        if ([original isEqual:@"glass"]) {
            UITableViewCell *cell = (UITableViewCell *)view;
            [CrystallSnowView decorate:cell for:nil];
            if (cell.backgroundConfiguration) {
                cell.backgroundConfiguration = [UIBackgroundConfiguration listGroupedCellConfiguration];
            } else {
                cell.backgroundColor = nil;
            }
        } else {
            view.backgroundColor = [original isKindOfClass:UIColor.class] ? original : nil;
        }
        if ([view isKindOfClass:WKWebView.class]) {
            [(WKWebView *)view evaluateJavaScript:@"document.documentElement.classList.remove('seethrough', 'ev')" completionHandler:nil];
        }
        objc_setAssociatedObject(view, CBOriginalColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [self.changed removeAllObjects];
}

@end
