#import "CrystallPadKeyboard.h"
#import "CrystallFocusStyle.h"

static __weak CrystallPadKeyboard *currentKeyboard;

static NSString *const KShift = @"⇧", *const KBack = @"⌫", *const KSpace = @"space",
    *const KEnter = @"↵", *const KClose = @"✕";

@interface CrystallPadKeyboard ()
@property(nonatomic) NSArray<NSArray<NSString *> *> *rows;
@property(nonatomic) NSMutableArray<NSMutableArray<UILabel *> *> *keyViews;
@property(nonatomic) UILabel *textLine, *helpLine;
@property(nonatomic) UIView *panel;
@property(nonatomic) NSInteger row, column;
@property(nonatomic) BOOL shift;
@end

@implementation CrystallPadKeyboard

+ (CrystallPadKeyboard *)current {
    CrystallPadKeyboard *kb = currentKeyboard;
    return kb.superview ? kb : nil;
}

+ (CrystallPadKeyboard *)showIn:(UIView *)host {
    [self.current dismiss];
    CrystallPadKeyboard *kb = [[CrystallPadKeyboard alloc] initWithFrame:host.bounds];
    kb.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [host addSubview:kb];
    currentKeyboard = kb;
    [kb setNeedsLayout];
    kb.panel.transform = CGAffineTransformMakeTranslation(0, 60);
    kb.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{
        kb.alpha = 1;
        kb.panel.transform = CGAffineTransformIdentity;
    }];
    return kb;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.layer.zPosition = 20000;
    // Taps outside the panel go through to what is behind it
    self.rows = @[
        @[@"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"0"],
        @[@"q", @"w", @"e", @"r", @"t", @"y", @"u", @"i", @"o", @"p"],
        @[@"a", @"s", @"d", @"f", @"g", @"h", @"j", @"k", @"l", @"'"],
        @[KShift, @"z", @"x", @"c", @"v", @"b", @"n", @"m", KBack],
        @[@".", @",", @"-", @"_", @"/", @":", @"?", @"!", @"@", @"#"],
        @[KClose, KSpace, KEnter]
    ];
    self.row = 1;
    self.column = 0;

    UIView *panel = [UIView new];
    panel.backgroundColor = [UIColor colorWithRed:0.07 green:0.06 blue:0.11 alpha:0.94];
    panel.layer.cornerRadius = 22;
    panel.layer.borderWidth = 1;
    panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    panel.layer.shadowColor = UIColor.blackColor.CGColor;
    panel.layer.shadowOpacity = 0.5;
    panel.layer.shadowRadius = 18;
    [self addSubview:panel];
    self.panel = panel;

    UILabel *text = [UILabel new];
    text.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightMedium];
    text.textColor = UIColor.whiteColor;
    text.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    text.layer.cornerRadius = 12;
    text.layer.masksToBounds = YES;
    text.lineBreakMode = NSLineBreakByTruncatingHead;
    [panel addSubview:text];
    self.textLine = text;

    UILabel *help = [UILabel new];
    help.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    help.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    help.textAlignment = NSTextAlignmentCenter;
    help.adjustsFontSizeToFitWidth = YES;
    help.minimumScaleFactor = 0.7;
    help.text = @"A type · B ⌫ · X space · Y ⇧ · ☰ enter · ⧉ close";
    [panel addSubview:help];
    self.helpLine = help;

    self.keyViews = [NSMutableArray new];
    for (NSInteger r = 0; r < self.rows.count; r++) {
        NSMutableArray *line = [NSMutableArray new];
        for (NSInteger c = 0; c < self.rows[r].count; c++) {
            UILabel *key = [UILabel new];
            key.textAlignment = NSTextAlignmentCenter;
            key.textColor = UIColor.whiteColor;
            key.layer.cornerRadius = 9;
            key.layer.masksToBounds = YES;
            key.userInteractionEnabled = YES;
            key.tag = r * 100 + c;
            [key addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(keyTapped:)]];
            [panel addSubview:key];
            [line addObject:key];
        }
        [self.keyViews addObject:line];
    }
    [self paint];
    return self;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

// How wide each key is, in key widths
- (CGFloat)unitsOf:(NSString *)key {
    if (key == KSpace) return 6;
    if (key == KClose || key == KEnter) return 2;
    if (key == KShift || key == KBack) return 1.5;
    return 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets safe = self.safeAreaInsets;
    CGFloat width = MIN(self.bounds.size.width - 24, 780);
    CGFloat pad = 12, gap = 6;
    CGFloat unit = (width - pad * 2 - gap * 9) / 10;
    CGFloat keyHeight = MIN(46, MAX(32, (self.bounds.size.height * 0.5 - 90) / 6));
    CGFloat height = pad + 44 + gap * 2 + (keyHeight + gap) * self.rows.count + 18 + pad;
    self.panel.frame = CGRectMake((self.bounds.size.width - width) / 2,
        self.bounds.size.height - safe.bottom - height - 10, width, height);
    self.textLine.frame = CGRectMake(pad, pad, width - pad * 2, 44);
    CGFloat y = pad + 44 + gap * 2;
    for (NSInteger r = 0; r < self.rows.count; r++) {
        NSArray<NSString *> *line = self.rows[r];
        CGFloat total = 0;
        for (NSString *key in line) total += [self unitsOf:key];
        CGFloat lineWidth = total * unit + (line.count - 1) * gap;
        CGFloat x = (width - lineWidth) / 2;
        for (NSInteger c = 0; c < line.count; c++) {
            CGFloat w = [self unitsOf:line[c]] * unit + ([self unitsOf:line[c]] - 1) * gap;
            self.keyViews[r][c].frame = CGRectMake(x, y, w, keyHeight);
            self.keyViews[r][c].font = [UIFont systemFontOfSize:keyHeight * 0.45 weight:UIFontWeightSemibold];
            x += w + gap;
        }
        y += keyHeight + gap;
    }
    self.helpLine.frame = CGRectMake(pad, y, width - pad * 2, 18);
}

- (NSString *)titleOf:(NSString *)key {
    if (key == KSpace) return @"␣";
    if (key.length == 1 && self.shift) return key.uppercaseString;
    return key;
}

- (void)paint {
    // The focus ring's colours (Settings > General > Focus ring)
    NSArray<UIColor *> *ringColors = [CrystallFocusStyle colors];
    UIColor *accent = ringColors[0];
    for (NSInteger r = 0; r < self.rows.count; r++) {
        for (NSInteger c = 0; c < self.rows[r].count; c++) {
            NSString *key = self.rows[r][c];
            UILabel *view = self.keyViews[r][c];
            view.text = [self titleOf:key];
            BOOL focused = r == self.row && c == self.column;
            BOOL special = key == KShift || key == KBack || key == KEnter || key == KClose || key == KSpace;
            if (focused) {
                view.backgroundColor = accent;
            } else if (key == KShift && self.shift) {
                view.backgroundColor = [accent colorWithAlphaComponent:0.45];
            } else {
                view.backgroundColor = [UIColor colorWithWhite:1 alpha:special ? 0.16 : 0.1];
            }
            view.transform = focused ? CGAffineTransformMakeScale(1.08, 1.08) : CGAffineTransformIdentity;
            view.layer.borderWidth = focused ? 2.5 : 0;
            view.layer.borderColor = ringColors[2].CGColor;
        }
    }
    [self refreshText];
}

- (void)refreshText {
    NSString *text = self.currentText ? self.currentText() : nil;
    if (text.length) {
        self.textLine.text = [NSString stringWithFormat:@"  %@▏", text];
        self.textLine.textColor = UIColor.whiteColor;
    } else {
        self.textLine.text = [NSString stringWithFormat:@"  %@", self.placeholder.length ? self.placeholder : @"▏"];
        self.textLine.textColor = [UIColor colorWithWhite:1 alpha:0.45];
    }
}

- (void)moveRow:(NSInteger)step {
    NSInteger next = self.row + step;
    if (next < 0) next = self.rows.count - 1;
    if (next >= (NSInteger)self.rows.count) next = 0;
    // Keep to the key closest to where the focus was
    CGFloat x = CGRectGetMidX(self.keyViews[self.row][self.column].frame);
    NSInteger best = 0;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (NSInteger c = 0; c < self.rows[next].count; c++) {
        CGFloat d = fabs(CGRectGetMidX(self.keyViews[next][c].frame) - x);
        if (d < bestDistance) { bestDistance = d; best = c; }
    }
    self.row = next;
    self.column = best;
}

- (void)type:(NSString *)key {
    if (key == KShift) {
        self.shift = !self.shift;
    } else if (key == KBack) {
        if (self.backspace) self.backspace();
    } else if (key == KSpace) {
        if (self.insert) self.insert(@" ");
    } else if (key == KEnter) {
        if (self.enter) self.enter();
    } else if (key == KClose) {
        [self dismiss];
        return;
    } else {
        if (self.insert) self.insert(self.shift ? key.uppercaseString : key);
        // Capitals are for one letter, like the iPad keyboard
        if (self.shift && key.length == 1 && [key rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound) {
            self.shift = NO;
        }
    }
    [self paint];
}

- (BOOL)press:(NSString *)button {
    if (!self.superview) return NO;
    if ([button isEqualToString:@"up"]) {
        [self moveRow:-1];
    } else if ([button isEqualToString:@"down"]) {
        [self moveRow:1];
    } else if ([button isEqualToString:@"left"]) {
        NSInteger count = self.rows[self.row].count;
        self.column = (self.column - 1 + count) % count;
    } else if ([button isEqualToString:@"right"]) {
        self.column = (self.column + 1) % self.rows[self.row].count;
    } else if ([button isEqualToString:@"a"]) {
        [self type:self.rows[self.row][self.column]];
        return YES;
    } else if ([button isEqualToString:@"b"]) {
        [self type:KBack];
        return YES;
    } else if ([button isEqualToString:@"x"]) {
        [self type:KSpace];
        return YES;
    } else if ([button isEqualToString:@"y"]) {
        [self type:KShift];
        return YES;
    } else if ([button isEqualToString:@"menu"]) {
        [self type:KEnter];
        return YES;
    } else if ([button isEqualToString:@"options"]) {
        [self dismiss];
        return YES;
    } else {
        return NO;
    }
    [self paint];
    return YES;
}

- (void)keyTapped:(UITapGestureRecognizer *)tap {
    NSInteger r = tap.view.tag / 100, c = tap.view.tag % 100;
    if (r >= (NSInteger)self.rows.count || c >= (NSInteger)self.rows[r].count) return;
    self.row = r;
    self.column = c;
    [self type:self.rows[r][c]];
}

- (void)dismiss {
    if (!self.superview) return;
    if (currentKeyboard == self) currentKeyboard = nil;
    void (^closed)(void) = self.closed;
    self.closed = nil;
    [UIView animateWithDuration:0.15 animations:^{
        self.alpha = 0;
        self.panel.transform = CGAffineTransformMakeTranslation(0, 40);
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
    if (closed) closed();
}

@end
