#import "CrystallFocusStyle.h"
#import "LauncherPreferences.h"
#import "utils.h"

NSString *const CrystallFocusStyleChangedNotification = @"CrystallFocusStyleChanged";

// key, then the three colours of the gradient
static NSArray<NSArray *> *CFPresets(void) {
    return @[
        @[@"crystal", @"#b46cff", @"#ff6ec7", @"#5aa8ff"],
        @[@"aurora", @"#3ef2a8", @"#2fd4f5", @"#a77bff"],
        @[@"sunset", @"#ff8a3d", @"#ff4f8b", @"#ffd23f"],
        @[@"ocean", @"#2ec5ff", @"#4f6bff", @"#36f0e0"],
        @[@"ember", @"#ff3b3b", @"#ff9a1f", @"#ffe14d"],
        @[@"candy", @"#ff7ad9", @"#7af0ff", @"#fff27a"],
        @[@"mono", @"#ffffff", @"#9a9aa6", @"#ffffff"]
    ];
}

static UIColor *CFColorFromHex(NSString *hex) {
    if (![hex isKindOfClass:NSString.class]) return nil;
    NSString *clean = [hex stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
    if (clean.length != 6) return nil;
    unsigned int value = 0;
    if (![[NSScanner scannerWithString:clean] scanHexInt:&value]) return nil;
    return [UIColor colorWithRed:((value >> 16) & 0xff) / 255.0 green:((value >> 8) & 0xff) / 255.0 blue:(value & 0xff) / 255.0 alpha:1];
}

static NSString *CFHexFromColor(UIColor *color) {
    CGFloat r = 1, g = 1, b = 1, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat white = 1;
        if ([color getWhite:&white alpha:&a]) r = g = b = white;
    }
    int ri = (int)lround(MAX(0, MIN(1, r)) * 255), gi = (int)lround(MAX(0, MIN(1, g)) * 255), bi = (int)lround(MAX(0, MIN(1, b)) * 255);
    return [NSString stringWithFormat:@"#%02x%02x%02x", ri, gi, bi];
}

// A colour halfway between two, for the third stop of a custom ring
static NSString *CFMix(NSString *a, NSString *b) {
    UIColor *ca = CFColorFromHex(a), *cb = CFColorFromHex(b);
    if (!ca || !cb) return a;
    CGFloat r1, g1, b1, a1, r2, g2, b2, a2;
    [ca getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
    [cb getRed:&r2 green:&g2 blue:&b2 alpha:&a2];
    // A little brighter than the plain middle, so the ring shimmers
    return CFHexFromColor([UIColor colorWithRed:MIN(1, (r1 + r2) / 2 + 0.12) green:MIN(1, (g1 + g2) / 2 + 0.12) blue:MIN(1, (b1 + b2) / 2 + 0.12) alpha:1]);
}

@interface CrystallFocusStyle ()
+ (NSString *)styleKey;
+ (void)changed;
@end

@implementation CrystallFocusStyle

+ (NSString *)styleKey {
    id key = getPrefObject(@"general.focus_style");
    return [key isKindOfClass:NSString.class] ? key : @"crystal";
}

+ (NSArray<NSString *> *)hexColors {
    NSString *key = [self styleKey];
    if ([key isEqualToString:@"custom"]) {
        NSString *a = getPrefObject(@"general.focus_color1"), *b = getPrefObject(@"general.focus_color2");
        if (!CFColorFromHex(a)) a = @"#b46cff";
        if (!CFColorFromHex(b)) b = @"#5aa8ff";
        return @[a, CFMix(a, b), b];
    }
    for (NSArray *preset in CFPresets()) {
        if ([preset[0] isEqualToString:key]) return [preset subarrayWithRange:NSMakeRange(1, 3)];
    }
    return [CFPresets()[0] subarrayWithRange:NSMakeRange(1, 3)];
}

+ (NSArray<UIColor *> *)colors {
    NSMutableArray *colors = [NSMutableArray new];
    for (NSString *hex in [self hexColors]) [colors addObject:CFColorFromHex(hex) ?: UIColor.whiteColor];
    return colors;
}

+ (BOOL)animated {
    id value = getPrefObject(@"general.focus_animated");
    return value ? [value boolValue] : YES;
}

+ (NSDictionary *)webStyle {
    return @{@"colors": [self hexColors], @"animated": @([self animated])};
}

+ (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:CrystallFocusStyleChangedNotification object:nil];
}

@end

#pragma mark - The ring

@interface CrystallFocusRingView ()
@property(nonatomic) CALayer *clip;
@property(nonatomic) CAGradientLayer *gradient;
@property(nonatomic) CAShapeLayer *shape;
@end

@implementation CrystallFocusRingView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    _cornerRadius = 14;
    _clip = [CALayer layer];
    _shape = [CAShapeLayer layer];
    _shape.fillColor = UIColor.clearColor.CGColor;
    _shape.strokeColor = UIColor.blackColor.CGColor;
    _shape.lineWidth = 3.5;
    _clip.mask = _shape;
    _gradient = [CAGradientLayer layer];
    _gradient.type = kCAGradientLayerConic;
    _gradient.startPoint = CGPointMake(0.5, 0.5);
    _gradient.endPoint = CGPointMake(0.5, 0);
    [_clip addSublayer:_gradient];
    [self.layer addSublayer:_clip];
    // The glow comes from the drawn outline
    self.layer.shadowOpacity = 0.85;
    self.layer.shadowRadius = 7;
    self.layer.shadowOffset = CGSizeZero;
    [self applyStyle];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applyStyle) name:CrystallFocusStyleChangedNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    [self setNeedsLayout];
}

- (void)applyStyle {
    NSArray<UIColor *> *colors = [CrystallFocusStyle colors];
    self.gradient.colors = @[(id)colors[0].CGColor, (id)colors[1].CGColor, (id)colors[2].CGColor, (id)colors[0].CGColor];
    self.layer.shadowColor = colors[0].CGColor;
    [self.gradient removeAnimationForKey:@"spin"];
    if ([CrystallFocusStyle animated] && !UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = @0;
        spin.toValue = @(M_PI * 2);
        spin.duration = 3.2;
        spin.repeatCount = HUGE_VALF;
        spin.removedOnCompletion = NO;
        [self.gradient addAnimation:spin forKey:@"spin"];
        // A soft breathing glow
        CABasicAnimation *glow = [CABasicAnimation animationWithKeyPath:@"shadowRadius"];
        glow.fromValue = @5;
        glow.toValue = @11;
        glow.duration = 1.4;
        glow.autoreverses = YES;
        glow.repeatCount = HUGE_VALF;
        glow.removedOnCompletion = NO;
        [self.layer addAnimation:glow forKey:@"glow"];
    } else {
        [self.layer removeAnimationForKey:@"glow"];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGRect bounds = self.bounds;
    self.clip.frame = bounds;
    CGFloat inset = self.shape.lineWidth / 2;
    CGRect outline = CGRectInset(bounds, inset, inset);
    self.shape.path = [UIBezierPath bezierPathWithRoundedRect:outline cornerRadius:MAX(0, self.cornerRadius - inset)].CGPath;
    // A square big enough to cover the outline while it turns
    CGFloat side = hypot(bounds.size.width, bounds.size.height);
    self.gradient.bounds = CGRectMake(0, 0, side, side);
    self.gradient.position = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    [CATransaction commit];
    // Animations stop when the view leaves the window; start them again
    if ([CrystallFocusStyle animated] && ![self.gradient animationForKey:@"spin"]) [self applyStyle];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self applyStyle];
}

- (void)appear {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    grow.fromValue = @0.96;
    grow.toValue = @1;
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[fade, grow];
    group.duration = 0.18;
    group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [self.layer addAnimation:group forKey:@"appear"];
}

@end

#pragma mark - Settings screen

@interface CrystallFocusStyleViewController () <UIColorPickerViewControllerDelegate>
@property(nonatomic) CrystallFocusRingView *previewRing;
@property(nonatomic) UIStackView *presetStack;
@property(nonatomic) NSMutableArray<UIButton *> *presetButtons;
@property(nonatomic) UIButton *color1, *color2;
@property(nonatomic) NSInteger pickingIndex;
@property(nonatomic) UISwitch *animatedSwitch;
@end

@implementation CrystallFocusStyleViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = localize(@"preference.title.focus_ring", nil);
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 22;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],
        [stack.centerXAnchor constraintEqualToAnchor:scroll.centerXAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor multiplier:1 constant:-48],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:620]
    ]];

    // A live preview: a settings button with the ring around it
    UIView *previewBox = [UIView new];
    previewBox.backgroundColor = [UIColor colorWithRed:0.09 green:0.08 blue:0.12 alpha:1];
    previewBox.layer.cornerRadius = 20;
    [previewBox.heightAnchor constraintEqualToConstant:170].active = YES;
    UIView *tile = [UIView new];
    tile.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    tile.layer.cornerRadius = 44;
    tile.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageView *gear = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"gearshape.fill"]];
    gear.tintColor = [UIColor colorWithWhite:0.85 alpha:1];
    gear.contentMode = UIViewContentModeScaleAspectFit;
    gear.translatesAutoresizingMaskIntoConstraints = NO;
    [tile addSubview:gear];
    [previewBox addSubview:tile];
    CrystallFocusRingView *ring = [CrystallFocusRingView new];
    ring.cornerRadius = 52;
    ring.translatesAutoresizingMaskIntoConstraints = NO;
    [previewBox addSubview:ring];
    self.previewRing = ring;
    [NSLayoutConstraint activateConstraints:@[
        [tile.centerXAnchor constraintEqualToAnchor:previewBox.centerXAnchor],
        [tile.centerYAnchor constraintEqualToAnchor:previewBox.centerYAnchor],
        [tile.widthAnchor constraintEqualToConstant:88],
        [tile.heightAnchor constraintEqualToConstant:88],
        [gear.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [gear.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
        [gear.widthAnchor constraintEqualToConstant:40],
        [gear.heightAnchor constraintEqualToConstant:40],
        [ring.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [ring.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
        [ring.widthAnchor constraintEqualToConstant:104],
        [ring.heightAnchor constraintEqualToConstant:104]
    ]];
    [stack addArrangedSubview:previewBox];

    // Presets
    [stack addArrangedSubview:[self heading:localize(@"crystall.focus.presets", nil)]];
    self.presetButtons = [NSMutableArray new];
    UIStackView *grid = [UIStackView new];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 10;
    UIStackView *row = nil;
    NSMutableArray *keys = [NSMutableArray new];
    for (NSArray *preset in CFPresets()) [keys addObject:preset[0]];
    [keys addObject:@"custom"];
    for (NSUInteger i = 0; i < keys.count; i++) {
        if (i % 4 == 0) {
            row = [UIStackView new];
            row.axis = UILayoutConstraintAxisHorizontal;
            row.spacing = 10;
            row.distribution = UIStackViewDistributionFillEqually;
            [grid addArrangedSubview:row];
        }
        [row addArrangedSubview:[self presetButton:keys[i]]];
    }
    while (row.arrangedSubviews.count < 4) [row addArrangedSubview:[UIView new]];
    [stack addArrangedSubview:grid];

    // Own colours
    [stack addArrangedSubview:[self heading:localize(@"crystall.focus.custom", nil)]];
    UIStackView *colorRow = [UIStackView new];
    colorRow.axis = UILayoutConstraintAxisHorizontal;
    colorRow.spacing = 10;
    colorRow.distribution = UIStackViewDistributionFillEqually;
    self.color1 = [self colorButton:1];
    self.color2 = [self colorButton:2];
    [colorRow addArrangedSubview:self.color1];
    [colorRow addArrangedSubview:self.color2];
    [stack addArrangedSubview:colorRow];

    // Turning
    UIView *animRow = [UIView new];
    animRow.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    animRow.layer.cornerRadius = 12;
    [animRow.heightAnchor constraintEqualToConstant:52].active = YES;
    UILabel *animLabel = [UILabel new];
    animLabel.text = localize(@"crystall.focus.animated", nil);
    animLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *animSwitch = [UISwitch new];
    animSwitch.on = [CrystallFocusStyle animated];
    animSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [animSwitch addTarget:self action:@selector(animatedChanged:) forControlEvents:UIControlEventValueChanged];
    self.animatedSwitch = animSwitch;
    [animRow addSubview:animLabel];
    [animRow addSubview:animSwitch];
    [NSLayoutConstraint activateConstraints:@[
        [animLabel.leadingAnchor constraintEqualToAnchor:animRow.leadingAnchor constant:16],
        [animLabel.centerYAnchor constraintEqualToAnchor:animRow.centerYAnchor],
        [animSwitch.trailingAnchor constraintEqualToAnchor:animRow.trailingAnchor constant:-16],
        [animSwitch.centerYAnchor constraintEqualToAnchor:animRow.centerYAnchor]
    ]];
    [stack addArrangedSubview:animRow];

    UILabel *note = [UILabel new];
    note.text = localize(@"crystall.focus.note", nil);
    note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    note.textColor = UIColor.secondaryLabelColor;
    note.numberOfLines = 0;
    [stack addArrangedSubview:note];

    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    }
    [self refresh];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UILabel *)heading:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textColor = UIColor.secondaryLabelColor;
    return label;
}

- (UIButton *)presetButton:(NSString *)key {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityIdentifier = key;
    button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    button.layer.cornerRadius = 14;
    [button.heightAnchor constraintEqualToConstant:74].active = YES;
    [button setTitle:localize([@"crystall.focus.preset." stringByAppendingString:key], nil) forState:UIControlStateNormal];
    [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.contentVerticalAlignment = UIControlContentVerticalAlignmentBottom;
    button.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 10, 4);
    // A swatch of the preset's gradient
    CAGradientLayer *swatch = [CAGradientLayer layer];
    swatch.frame = CGRectMake(0, 0, 0, 0);
    swatch.cornerRadius = 9;
    swatch.startPoint = CGPointMake(0, 0.5);
    swatch.endPoint = CGPointMake(1, 0.5);
    swatch.name = @"swatch";
    [button.layer addSublayer:swatch];
    [button addTarget:self action:@selector(presetTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.presetButtons addObject:button];
    return button;
}

- (UIButton *)colorButton:(NSInteger)index {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = index;
    button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    button.layer.cornerRadius = 12;
    [button.heightAnchor constraintEqualToConstant:52].active = YES;
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [button addTarget:self action:@selector(pickColor:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    for (UIButton *button in self.presetButtons) {
        for (CALayer *layer in button.layer.sublayers) {
            if ([layer.name isEqualToString:@"swatch"]) layer.frame = CGRectMake(12, 12, button.bounds.size.width - 24, 22);
        }
    }
}

- (NSArray *)colorsForPreset:(NSString *)key {
    if ([key isEqualToString:@"custom"]) {
        NSString *a = getPrefObject(@"general.focus_color1"), *b = getPrefObject(@"general.focus_color2");
        if (!CFColorFromHex(a)) a = @"#b46cff";
        if (!CFColorFromHex(b)) b = @"#5aa8ff";
        return @[a, CFMix(a, b), b];
    }
    for (NSArray *preset in CFPresets()) {
        if ([preset[0] isEqualToString:key]) return [preset subarrayWithRange:NSMakeRange(1, 3)];
    }
    return @[@"#ffffff", @"#ffffff", @"#ffffff"];
}

- (void)refresh {
    NSString *current = [CrystallFocusStyle styleKey];
    for (UIButton *button in self.presetButtons) {
        NSString *key = button.accessibilityIdentifier;
        BOOL on = [key isEqualToString:current];
        button.layer.borderWidth = on ? 3 : 0;
        button.layer.borderColor = [CrystallFocusStyle colors][0].CGColor;
        for (CALayer *layer in button.layer.sublayers) {
            if (![layer.name isEqualToString:@"swatch"]) continue;
            NSMutableArray *cg = [NSMutableArray new];
            for (NSString *hex in [self colorsForPreset:key]) [cg addObject:(id)CFColorFromHex(hex).CGColor];
            ((CAGradientLayer *)layer).colors = cg;
        }
    }
    NSArray *custom = [self colorsForPreset:@"custom"];
    for (UIButton *button in @[self.color1, self.color2]) {
        NSString *hex = custom[button.tag == 1 ? 0 : 2];
        UIImage *dot = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:CFColorFromHex(hex) renderingMode:UIImageRenderingModeAlwaysOriginal];
        [button setImage:dot forState:UIControlStateNormal];
        [button setTitle:[NSString stringWithFormat:@"  %@", localize(button.tag == 1 ? @"crystall.focus.color1" : @"crystall.focus.color2", nil)] forState:UIControlStateNormal];
    }
    [self.previewRing applyStyle];
}

- (void)presetTapped:(UIButton *)button {
    setPrefObject(@"general.focus_style", button.accessibilityIdentifier);
    [CrystallFocusStyle changed];
    [self refresh];
}

- (void)animatedChanged:(UISwitch *)sender {
    setPrefObject(@"general.focus_animated", @(sender.on));
    [CrystallFocusStyle changed];
    [self refresh];
}

- (void)pickColor:(UIButton *)button {
    self.pickingIndex = button.tag;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = NO;
    picker.selectedColor = CFColorFromHex([self colorsForPreset:@"custom"][button.tag == 1 ? 0 : 2]) ?: UIColor.whiteColor;
    picker.title = localize(button.tag == 1 ? @"crystall.focus.color1" : @"crystall.focus.color2", nil);
    picker.modalPresentationStyle = UIModalPresentationPopover;
    picker.popoverPresentationController.sourceView = button;
    picker.popoverPresentationController.sourceRect = button.bounds;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)colorPickerViewController:(UIColorPickerViewController *)viewController didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    setPrefObject(self.pickingIndex == 1 ? @"general.focus_color1" : @"general.focus_color2", CFHexFromColor(color));
    // Picking a colour switches to the own colours
    setPrefObject(@"general.focus_style", @"custom");
    [CrystallFocusStyle changed];
    [self refresh];
}

// iOS 14 calls this one instead
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self colorPickerViewController:viewController didSelectColor:viewController.selectedColor continuously:NO];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self refresh];
}

@end
