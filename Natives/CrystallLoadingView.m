#import "CrystallLoadingView.h"
#import "PLProfiles.h"
#import "utils.h"

#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

// Launch stages, in the order the log reports them
typedef NS_ENUM(NSInteger, CrystallLoadingStage) {
    CrystallLoadingStagePreparing = 0,
    CrystallLoadingStageJavaPrepare,
    CrystallLoadingStageJavaStart,
    CrystallLoadingStageMinecraft,
    CrystallLoadingStageLoader,
    CrystallLoadingStageMods,
    CrystallLoadingStageMixin,
    CrystallLoadingStageGraphics,
    CrystallLoadingStageDone
};

static CGFloat CrystallStageProgress(NSInteger stage) {
    static const CGFloat progress[] = {0.04, 0.10, 0.18, 0.28, 0.36, 0.44, 0.54, 0.74, 1.0};
    stage = MAX(0, MIN(stage, CrystallLoadingStageDone));
    return progress[stage];
}

static NSString *CrystallStageText(NSInteger stage, NSInteger mods) {
    switch (stage) {
        case CrystallLoadingStageJavaPrepare: return localize(@"loading.stage.java_prepare", nil);
        case CrystallLoadingStageJavaStart: return localize(@"loading.stage.java_start", nil);
        case CrystallLoadingStageMinecraft: return localize(@"loading.stage.minecraft", nil);
        case CrystallLoadingStageLoader: return localize(@"loading.stage.loader", nil);
        case CrystallLoadingStageMods:
            return mods > 0 ? [NSString stringWithFormat:localize(@"loading.stage.mods", nil), (int)mods] : localize(@"loading.stage.loader", nil);
        case CrystallLoadingStageMixin: return localize(@"loading.stage.mixin", nil);
        case CrystallLoadingStageGraphics: return localize(@"loading.stage.graphics", nil);
        case CrystallLoadingStageDone: return localize(@"loading.stage.done", nil);
        default: return localize(@"loading.stage.preparing", nil);
    }
}

static const NSInteger CrystallTipCount = 7;

static UIColor *CrystallColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:a];
}

static UIFont *CrystallRoundedFont(CGFloat size, UIFontWeight weight) {
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *rounded = [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return rounded ? [UIFont fontWithDescriptor:rounded size:size] : font;
}

// Read by the log thread and the render thread, so they skip all work once loading is over
static atomic_bool loadingActive;
static atomic_bool firstFrameSeen;
static __weak CrystallLoadingView *activeLoadingView;

#pragma mark - Progress bar

@interface CrystallLoadingFill : UIView
@end

@implementation CrystallLoadingFill
+ (Class)layerClass {
    return CAGradientLayer.class;
}
@end

@interface CrystallLoadingTrack : UIView
@property(nonatomic) CGFloat progress;
@property(nonatomic) CrystallLoadingFill *fill;
@end

@implementation CrystallLoadingTrack

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    self.layer.cornerRadius = 3;
    self.clipsToBounds = YES;
    self.fill = [[CrystallLoadingFill alloc] initWithFrame:CGRectZero];
    CAGradientLayer *gradient = (CAGradientLayer *)self.fill.layer;
    gradient.colors = @[(id)CrystallColor(139, 70, 200, 1).CGColor, (id)CrystallColor(226, 160, 255, 1).CGColor];
    gradient.startPoint = CGPointMake(0, 0.5);
    gradient.endPoint = CGPointMake(1, 0.5);
    gradient.cornerRadius = 3;
    [self addSubview:self.fill];
    return self;
}

- (void)setProgress:(CGFloat)progress {
    _progress = MAX(0, MIN(1, progress));
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    self.fill.frame = CGRectMake(0, 0, round(bounds.size.width * self.progress), bounds.size.height);
}

@end

#pragma mark - Loading view

@interface CrystallLoadingView ()
@property(nonatomic) CAGradientLayer *background;
@property(nonatomic) CAGradientLayer *glow;
@property(nonatomic) UIView *logoContainer;
@property(nonatomic) UILabel *titleLabel;
@property(nonatomic) UILabel *subtitleLabel;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) UILabel *hintLabel;
@property(nonatomic) UILabel *tipLabel;
@property(nonatomic) CrystallLoadingTrack *track;
@property(nonatomic) NSTimer *timer;
@property(nonatomic) NSInteger stage;
@property(nonatomic) NSInteger mods;
@property(nonatomic) NSInteger tipIndex;
@property(nonatomic) NSInteger ticks;
@property(nonatomic) CFTimeInterval startTime;
@property(nonatomic) BOOL finishing;
@end

@implementation CrystallLoadingView

- (instancetype)initWithFrame:(CGRect)frame metadata:(NSDictionary *)metadata {
    self = [super initWithFrame:frame];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = CrystallColor(13, 10, 20, 1);
    self.startTime = CACurrentMediaTime();
    self.tipIndex = arc4random_uniform((uint32_t)CrystallTipCount);

    self.background = [CAGradientLayer layer];
    self.background.colors = @[(id)CrystallColor(16, 11, 26, 1).CGColor,
                               (id)CrystallColor(28, 17, 48, 1).CGColor,
                               (id)CrystallColor(44, 22, 70, 1).CGColor];
    self.background.startPoint = CGPointMake(0, 0);
    self.background.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:self.background];

    self.glow = [CAGradientLayer layer];
    self.glow.type = kCAGradientLayerRadial;
    self.glow.colors = @[(id)CrystallColor(176, 84, 236, 0.42).CGColor, (id)CrystallColor(176, 84, 236, 0).CGColor];
    self.glow.startPoint = CGPointMake(0.5, 0.5);
    self.glow.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:self.glow];

    // Logo: the app icon with rounded corners and a soft glow
    self.logoContainer = [[UIView alloc] initWithFrame:CGRectZero];
    self.logoContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.logoContainer.layer.shadowColor = CrystallColor(190, 90, 255, 1).CGColor;
    self.logoContainer.layer.shadowOpacity = 0.55;
    self.logoContainer.layer.shadowRadius = 26;
    self.logoContainer.layer.shadowOffset = CGSizeZero;
    UIImageView *logo = [[UIImageView alloc] initWithFrame:CGRectZero];
    logo.translatesAutoresizingMaskIntoConstraints = NO;
    logo.image = [UIImage imageWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"crystall-logo" ofType:@"png"]];
    logo.contentMode = UIViewContentModeScaleAspectFill;
    logo.layer.cornerRadius = 26;
    logo.layer.cornerCurve = kCACornerCurveContinuous;
    logo.clipsToBounds = YES;
    [self.logoContainer addSubview:logo];

    self.titleLabel = [self labelWithFont:CrystallRoundedFont(30, UIFontWeightBold) color:UIColor.whiteColor];
    self.subtitleLabel = [self labelWithFont:[UIFont systemFontOfSize:17 weight:UIFontWeightMedium] color:[UIColor colorWithWhite:1 alpha:0.6]];
    self.statusLabel = [self labelWithFont:[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold] color:[UIColor colorWithWhite:1 alpha:0.85]];
    self.hintLabel = [self labelWithFont:[UIFont systemFontOfSize:14 weight:UIFontWeightMedium] color:CrystallColor(255, 184, 77, 1)];
    self.hintLabel.text = localize(@"loading.stikdebug", nil);
    self.hintLabel.hidden = YES;
    self.tipLabel = [self labelWithFont:[UIFont systemFontOfSize:15] color:[UIColor colorWithWhite:1 alpha:0.55]];

    self.titleLabel.text = [self profileName];
    self.subtitleLabel.text = [self versionTextFrom:metadata];

    self.track = [[CrystallLoadingTrack alloc] initWithFrame:CGRectZero];
    self.track.translatesAutoresizingMaskIntoConstraints = NO;
    self.track.progress = CrystallStageProgress(CrystallLoadingStagePreparing);

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.logoContainer, self.titleLabel, self.subtitleLabel, self.track, self.statusLabel, self.hintLabel]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 10;
    [stack setCustomSpacing:26 afterView:self.logoContainer];
    [stack setCustomSpacing:4 afterView:self.titleLabel];
    [stack setCustomSpacing:30 afterView:self.subtitleLabel];
    [stack setCustomSpacing:12 afterView:self.track];
    [stack setCustomSpacing:14 afterView:self.statusLabel];
    [self addSubview:stack];
    [self addSubview:self.tipLabel];

    NSLayoutConstraint *trackWidth = [self.track.widthAnchor constraintEqualToConstant:340];
    trackWidth.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [self.logoContainer.widthAnchor constraintEqualToConstant:116],
        [self.logoContainer.heightAnchor constraintEqualToConstant:116],
        [logo.leadingAnchor constraintEqualToAnchor:self.logoContainer.leadingAnchor],
        [logo.trailingAnchor constraintEqualToAnchor:self.logoContainer.trailingAnchor],
        [logo.topAnchor constraintEqualToAnchor:self.logoContainer.topAnchor],
        [logo.bottomAnchor constraintEqualToAnchor:self.logoContainer.bottomAnchor],

        [stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor constant:-24],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:32],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-32],

        trackWidth,
        [self.track.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor constant:-64],
        [self.track.heightAnchor constraintEqualToConstant:6],
        [self.hintLabel.widthAnchor constraintLessThanOrEqualToConstant:420],

        [self.tipLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [self.tipLabel.bottomAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.bottomAnchor constant:-28],
        [self.tipLabel.widthAnchor constraintLessThanOrEqualToConstant:600],
        [self.tipLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:40],
        [self.tipLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-40],
    ]];

    [self updateStatus];
    [self showTip];
    [self startAnimations];

    __weak CrystallLoadingView *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf tick];
    }];

    activeLoadingView = self;
    atomic_store(&firstFrameSeen, false);
    atomic_store(&loadingActive, true);
    return self;
}

- (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = font;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

- (NSString *)profileName {
    NSDictionary *profile = PLProfiles.current.selectedProfile;
    NSString *name = [profile[@"name"] isKindOfClass:NSString.class] ? profile[@"name"] : nil;
    if (name.length == 0) name = PLProfiles.current.selectedProfileName;
    return name.length > 0 ? name : @"Minecraft";
}

- (NSString *)versionTextFrom:(NSDictionary *)metadata {
    if (![metadata isKindOfClass:NSDictionary.class]) return @"";
    NSString *versionId = [metadata[@"id"] isKindOfClass:NSString.class] ? metadata[@"id"] : @"";
    NSString *minecraft = [metadata[@"inheritsFrom"] isKindOfClass:NSString.class] ? metadata[@"inheritsFrom"] : versionId;
    NSString *loader = nil;
    NSString *lower = versionId.lowercaseString;
    if ([lower hasPrefix:@"fabric-loader-"]) loader = @"Fabric";
    else if ([lower hasPrefix:@"quilt-loader-"]) loader = @"Quilt";
    else if ([lower containsString:@"neoforge"]) loader = @"NeoForge";
    else if ([lower containsString:@"forge"]) loader = @"Forge";
    else if ([lower containsString:@"optifine"]) loader = @"OptiFine";
    NSString *text = minecraft.length > 0 ? [NSString stringWithFormat:localize(@"loading.minecraft", nil), minecraft] : @"";
    if (loader) text = text.length > 0 ? [NSString stringWithFormat:@"%@ · %@", text, loader] : loader;
    return text;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.background.frame = self.bounds;
    CGPoint center = [self convertPoint:CGPointMake(58, 58) fromView:self.logoContainer];
    CGFloat size = 460;
    self.glow.frame = CGRectMake(center.x - size / 2, center.y - size / 2, size, size);
    [CATransaction commit];
}

- (void)startAnimations {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CABasicAnimation *floatAnimation = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    floatAnimation.fromValue = @0;
    floatAnimation.toValue = @(-8);
    floatAnimation.duration = 2.4;
    floatAnimation.autoreverses = YES;
    floatAnimation.repeatCount = HUGE_VALF;
    floatAnimation.removedOnCompletion = NO;
    floatAnimation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.logoContainer.layer addAnimation:floatAnimation forKey:@"float"];

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
    pulse.fromValue = @0.6;
    pulse.toValue = @1.0;
    pulse.duration = 2.4;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    pulse.removedOnCompletion = NO;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.glow addAnimation:pulse forKey:@"pulse"];
}

- (void)setTrackProgress:(CGFloat)progress duration:(NSTimeInterval)duration {
    if (progress <= self.track.progress) return;
    self.track.progress = progress;
    [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        [self.track layoutIfNeeded];
    } completion:nil];
}

- (void)updateStatus {
    NSString *text = CrystallStageText(self.stage, self.mods);
    int seconds = (int)(CACurrentMediaTime() - self.startTime);
    if (seconds >= 1 && self.stage != CrystallLoadingStageDone) {
        text = [NSString stringWithFormat:@"%@  ·  %@", text, [NSString stringWithFormat:localize(@"loading.elapsed", nil), seconds]];
    }
    self.statusLabel.text = text;
}

- (void)showTip {
    NSString *key = [NSString stringWithFormat:@"loading.tip.%d", (int)(self.tipIndex % CrystallTipCount) + 1];
    self.tipLabel.text = localize(key, nil);
}

- (void)tick {
    if (self.finishing) return;
    self.ticks++;
    // Creep towards the next stage, so the bar never looks stuck during a long step
    CGFloat cap = CrystallStageProgress(self.stage + 1) - 0.03;
    if (self.track.progress < cap) {
        [self setTrackProgress:self.track.progress + (cap - self.track.progress) * 0.04 duration:0.5];
    }
    [self updateStatus];
    if (self.ticks % 16 == 0) {
        self.tipIndex++;
        [UIView transitionWithView:self.tipLabel duration:0.4 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            [self showTip];
        } completion:nil];
    }
}

- (void)advanceToStage:(NSInteger)stage mods:(NSInteger)mods stikDebug:(BOOL)stikDebug {
    if (self.finishing) return;
    if (stikDebug && self.hintLabel.hidden) {
        self.hintLabel.alpha = 0;
        self.hintLabel.hidden = NO;
        [UIView animateWithDuration:0.3 animations:^{
            self.hintLabel.alpha = 1;
        }];
    }
    if (mods >= 0) self.mods = mods;
    if (stage > self.stage) {
        self.stage = stage;
        [self setTrackProgress:CrystallStageProgress(stage) duration:0.35];
    }
    [self updateStatus];
}

- (void)stopUpdates {
    self.finishing = YES;
    [self.timer invalidate];
    self.timer = nil;
    if (activeLoadingView == self) {
        atomic_store(&loadingActive, false);
    }
}

- (void)finish {
    if (self.finishing) return;
    [self stopUpdates];
    self.stage = CrystallLoadingStageDone;
    [self updateStatus];
    self.track.progress = 1;
    [UIView animateWithDuration:0.25 animations:^{
        [self.track layoutIfNeeded];
    }];
    [UIView animateWithDuration:0.45 delay:0.25 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.alpha = 0;
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
}

- (void)removeNow {
    [self stopUpdates];
    [self removeFromSuperview];
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    [super willMoveToSuperview:newSuperview];
    if (!newSuperview) {
        [self stopUpdates];
    }
}

@end

#pragma mark - Hooks from the log thread, the renderer and the exit handler

void CrystallLoadingNoteLog(const char *text) {
    if (!text || !atomic_load(&loadingActive)) return;
    NSInteger stage = -1, mods = -1;
    BOOL stikDebug = NO;
    if (strstr(text, "Beginning JVM launch")) stage = MAX(stage, CrystallLoadingStageJavaPrepare);
    if (strstr(text, "Calling JLI_Launch")) stage = MAX(stage, CrystallLoadingStageJavaStart);
    if (strstr(text, "Launching Minecraft")) stage = MAX(stage, CrystallLoadingStageMinecraft);
    if (strstr(text, "with Fabric Loader") || strstr(text, "with Quilt Loader") ||
        strstr(text, "ModLauncher") || strstr(text, "FML")) {
        stage = MAX(stage, CrystallLoadingStageLoader);
    }
    for (const char *match = strstr(text, "Loading "); match; match = strstr(match + 8, "Loading ")) {
        int count;
        if (sscanf(match, "Loading %d mods", &count) == 1) {
            mods = count;
            stage = MAX(stage, CrystallLoadingStageMods);
        }
    }
    if (strstr(text, "SpongePowered MIXIN")) stage = MAX(stage, CrystallLoadingStageMixin);
    if (strstr(text, "Initializing MobileGlues") || strstr(text, "EGL initialized") ||
        strstr(text, "Backend library:")) {
        stage = MAX(stage, CrystallLoadingStageGraphics);
    }
    if (strstr(text, "staying attached to StikDebug")) stikDebug = YES;
    if (stage < 0 && mods < 0 && !stikDebug) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [activeLoadingView advanceToStage:stage mods:mods stikDebug:stikDebug];
    });
}

void CrystallLoadingFirstFrame(void) {
    if (!atomic_load(&loadingActive)) return;
    if (atomic_exchange(&firstFrameSeen, true)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [activeLoadingView finish];
    });
}

void CrystallLoadingUsesVulkan(void) {
    if (!atomic_load(&loadingActive)) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [activeLoadingView finish];
    });
}

void CrystallLoadingGameEnded(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [activeLoadingView removeNow];
    });
}
