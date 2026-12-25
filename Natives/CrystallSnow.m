#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "CrystallSnow.h"
#import "LauncherPreferences.h"

static const void *CSCapKey = &CSCapKey;

@interface CrystallSnowView ()
@property(nonatomic) CGSize made;
@property(nonatomic) NSString *event;
@end

@implementation CrystallSnowView

+ (Class)layerClass { return CAEmitterLayer.class; }

+ (NSString *)eventOn:(NSDate *)date {
    NSDateComponents *day = [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian] components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    NSInteger m = day.month, d = day.day, y = day.year;
    if ((m == 12 && d == 31) || (m == 1 && d == 1)) return @"newyear";
    if (m == 12 || (m == 1 && d <= 6)) return @"christmas";
    if ((m == 10 && d >= 17) || (m == 11 && d == 1)) return @"halloween";
    // Easter Sunday of the year, as a day of March (32 is April 1): from nine days before to Easter Monday
    NSInteger a = y % 19, b = y / 100, c = y % 100, h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30;
    NSInteger l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7, sunday = h + l - 7 * ((a + 11 * h + 22 * l) / 451) + 22;
    NSInteger leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    NSInteger today = m == 2 ? d - 28 - leap : m == 3 ? d : m == 4 ? d + 31 : -999;
    if (today >= sunday - 9 && today <= sunday + 1) return @"easter";
    // Carnival: from the Thursday before Lent to Shrove Tuesday. It goes before the days of Valentine's, but not on the 14th itself
    if (today >= sunday - 52 && today <= sunday - 47 && !(m == 2 && d == 14)) return @"carnival";
    if (m == 2 && d >= 7 && d <= 14) return @"valentine";
    // Minecraft's birthday (May 17), and the summer holidays
    if (m == 5 && d >= 15 && d <= 19) return @"birthday";
    return m == 7 || m == 8 ? @"summer" : nil;
}

+ (NSString *)event { return getPrefBool(@"general.christmas") ? [self eventOn:NSDate.date] : nil; }

+ (NSString *)scene {
    NSString *event = self.event;
    return [event isEqualToString:@"christmas"] ? @"winter" : event;
}

+ (NSString *)script {
    NSString *event = self.event;
    if (!event) return @"document.documentElement.classList.remove('ev');";
    // Only when it is another one: this runs again and again
    return [NSString stringWithFormat:@"(function(l) { if (l.contains('ev') && l.contains('ev-%@')) return; l.remove('ev-carnival', 'ev-birthday', 'ev-summer', 'ev-christmas', 'ev-newyear', 'ev-valentine', 'ev-easter', 'ev-halloween'); l.add('ev', 'ev-%@'); })(document.documentElement.classList);", event, event];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    _event = CrystallSnowView.event ?: @"christmas";
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    return self;
}

// What falls: a flake, a strip of paper, a heart, a petal, a leaf. White, the cells colour it
+ (UIImage *)pieceFor:(NSString *)event {
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!made) made = [NSMutableDictionary new];
    if (made[event]) return made[event];
    BOOL snow = [event isEqualToString:@"christmas"];
    CGSize size = snow ? CGSizeMake(8, 8) : CGSizeMake(16, 16);
    return made[event] = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor setFill];
        UIBezierPath *path;
        if (snow) path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 6, 6)];
        else if ([event isEqualToString:@"carnival"]) path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 10, 10)];
        else if ([event isEqualToString:@"birthday"]) path = [UIBezierPath bezierPathWithRect:CGRectMake(4, 4, 8, 8)];
        else if ([event isEqualToString:@"summer"]) {
            path = [UIBezierPath new];
            [path moveToPoint:CGPointMake(8, 1)];
            CGFloat at[][2] = {{9.8, 6.2}, {15, 8}, {9.8, 9.8}, {8, 15}, {6.2, 9.8}, {1, 8}, {6.2, 6.2}};
            for (int i = 0; i < 7; i++) [path addLineToPoint:CGPointMake(at[i][0], at[i][1])];
        }
        else if ([event isEqualToString:@"newyear"]) path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5, 2, 6, 12) cornerRadius:1];
        else if ([event isEqualToString:@"easter"]) {
            path = [UIBezierPath new];
            [path moveToPoint:CGPointMake(8, 1)];
            [path addCurveToPoint:CGPointMake(8, 15) controlPoint1:CGPointMake(15, 5) controlPoint2:CGPointMake(13, 14)];
            [path addCurveToPoint:CGPointMake(8, 1) controlPoint1:CGPointMake(3, 14) controlPoint2:CGPointMake(1, 5)];
        } else if ([event isEqualToString:@"halloween"]) {
            path = [UIBezierPath new];
            CGFloat at[][2] = {{8, 0.5}, {9.6, 4}, {12.4, 2.8}, {11.8, 6}, {15.5, 6.6}, {12.4, 9}, {13.4, 11.6}, {9, 11}, {8.5, 15.5}, {7.5, 15.5}, {7, 11}, {2.6, 11.6}, {3.6, 9}, {0.5, 6.6}, {4.2, 6}, {3.6, 2.8}, {6.4, 4}};
            [path moveToPoint:CGPointMake(at[0][0], at[0][1])];
            for (int i = 1; i < 17; i++) [path addLineToPoint:CGPointMake(at[i][0], at[i][1])];
        } else {
            path = [UIBezierPath new];
            [path moveToPoint:CGPointMake(8, 14.5)];
            [path addCurveToPoint:CGPointMake(8, 4.5) controlPoint1:CGPointMake(-3, 6.5) controlPoint2:CGPointMake(3, -1.5)];
            [path addCurveToPoint:CGPointMake(8, 14.5) controlPoint1:CGPointMake(13, -1.5) controlPoint2:CGPointMake(19, 6.5)];
        }
        [path closePath];
        [path fill];
    }];
}

+ (NSArray<NSNumber *> *)coloursFor:(NSString *)event {
    return @{@"newyear": @[@0xf6cf57, @0xf0f2fa, @0xff6b7d, @0x58cdf5, @0xb58bff], @"valentine": @[@0xe0466f, @0xff8fab, @0xffc6d4],
        @"carnival": @[@0xffd23f, @0xff5d8f, @0x3ec1d3, @0x8ac926, @0xa66cff], @"summer": @[@0xffe08a, @0xfff6d5, @0xffc94d],
        @"birthday": @[@0x6fbb45, @0x4f9a3f, @0x9b6b43, @0xffd95a], @"easter": @[@0xffd6e2, @0xf2aac1, @0xfff3f6], @"halloween": @[@0xd9691e, @0xb0421c, @0xe0a02e]}[event];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, self.made) || size.width < 1) return;
    self.made = size;
    CAEmitterLayer *layer = (CAEmitterLayer *)self.layer;
    layer.emitterShape = kCAEmitterLayerLine;
    layer.emitterPosition = CGPointMake(size.width / 2, -10);
    layer.emitterSize = CGSizeMake(size.width * 1.2, 1);
    if (UIAccessibilityIsReduceMotionEnabled()) {
        layer.emitterCells = @[];
        return;
    }
    NSMutableArray *cells = [NSMutableArray new];
    UIImage *piece = [CrystallSnowView pieceFor:self.event];
    NSArray<NSNumber *> *colours = [CrystallSnowView coloursFor:self.event];
    for (NSNumber *colour in colours) { // fewer than flakes, they turn as they fall
        NSInteger rgb = colour.integerValue;
        BOOL paper = [self.event isEqualToString:@"newyear"];
        CGFloat speed = paper ? 58 : 34;
        CAEmitterCell *cell = [CAEmitterCell emitterCell];
        cell.contents = (id)piece.CGImage;
        cell.contentsScale = piece.scale;
        cell.velocity = speed;
        cell.velocityRange = speed * 0.4;
        cell.emissionLongitude = M_PI; // down
        cell.emissionRange = 0.5;
        cell.xAcceleration = paper ? 0 : -1.2;
        cell.spin = 0.4;
        cell.spinRange = paper ? 5 : 1.8;
        cell.scale = paper ? 0.42 : 0.62;
        cell.scaleRange = 0.25;
        cell.alphaRange = 0.2;
        cell.color = [UIColor colorWithRed:(rgb >> 16) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:0.85].CGColor;
        cell.lifetime = (size.height + 40) / (speed * 0.6);
        cell.birthRate = size.width / (paper ? 420 : 700) / colours.count * 1.5;
        [cells addObject:cell];
    }
    // Far, middle and near flakes: the nearer ones are larger, faster and fewer
    for (int i = 0; i < 3 && !colours; i++) {
        CAEmitterCell *cell = [CAEmitterCell emitterCell];
        cell.contents = (id)piece.CGImage;
        cell.contentsScale = piece.scale;
        CGFloat speed = 26 + 16 * i;
        cell.velocity = speed;
        cell.velocityRange = speed * 0.3;
        cell.emissionLongitude = M_PI; // down
        cell.emissionRange = 0.35;
        cell.xAcceleration = i - 0.6;
        cell.scale = 0.28 + 0.2 * i;
        cell.scaleRange = 0.1;
        cell.alphaRange = 0.25;
        cell.color = [UIColor colorWithWhite:1 alpha:0.5 + 0.15 * i].CGColor;
        cell.lifetime = (size.height + 40) / (speed * 0.7);
        cell.birthRate = size.width / (150 + 110 * i);
        [cells addObject:cell];
    }
    layer.emitterCells = cells;
}

+ (UIImage *)cap {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize size = CGSizeMake(168, 13);
        image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithRed:0.95 green:0.965 blue:0.99 alpha:1] setFill];
            UIBezierPath *snow = [UIBezierPath new];
            [snow moveToPoint:CGPointMake(0, 4)];
            // soft bumps on top, longer and shorter drips below
            CGFloat top[] = {2, 1, 2.5, 1.5, 0.8, 2.2, 1.4}, low[] = {8, 12, 7.5, 10.5, 8, 12.5, 7};
            for (int i = 0; i < 7; i++) [snow addQuadCurveToPoint:CGPointMake(24 * (i + 1), 4) controlPoint:CGPointMake(24 * i + 12, top[i] - 2)];
            [snow addLineToPoint:CGPointMake(168, 6)];
            for (int i = 6; i >= 0; i--) [snow addCurveToPoint:CGPointMake(24 * i, 6) controlPoint1:CGPointMake(24 * i + 18, low[i]) controlPoint2:CGPointMake(24 * i + 6, low[i])];
            [snow closePath];
            [snow fill];
        }];
        image = [image resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeTile];
    });
    return image;
}

+ (void)decorate:(UITableViewCell *)cell for:(NSString *)event {
    UIImageView *cap = objc_getAssociatedObject(cell, CSCapKey);
    if (!event) {
        cap.hidden = YES;
        return;
    }
    if (!cap) {
        cap = [[UIImageView alloc] init];
        cap.userInteractionEnabled = NO;
        cap.layer.cornerRadius = 5;
        cap.clipsToBounds = YES;
        objc_setAssociatedObject(cell, CSCapKey, cap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (cap.superview != cell) [cell addSubview:cap];
    BOOL snow = [event isEqualToString:@"christmas"];
    if (![cap.accessibilityIdentifier isEqualToString:event]) {
        cap.accessibilityIdentifier = event;
        // The same pictures as --cap in events.css
        cap.image = snow ? self.cap : [[UIImage imageNamed:[@"event-" stringByAppendingString:event]] resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeTile];
    }
    // Only on the straight part between the round corners
    CGFloat corner = 14;
    if (@available(iOS 26.0, *)) corner = 24;
    CGRect frame = CGRectMake(corner, snow ? -3 : -5, MAX(0, cell.bounds.size.width - 2 * corner), snow ? 13 : 20);
    if (!CGRectEqualToRect(cap.frame, frame)) cap.frame = frame;
    cap.hidden = NO;
}

@end
