#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "CrystallSnow.h"
#import "LauncherPreferences.h"

static const void *CSCapKey = &CSCapKey;

@interface CrystallSnowView ()
@property(nonatomic) CGSize made;
@end

@implementation CrystallSnowView

+ (Class)layerClass { return CAEmitterLayer.class; }

+ (BOOL)christmas {
    if (!getPrefBool(@"general.christmas")) return NO;
    NSDateComponents *today = [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian] components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:NSDate.date];
    return today.month == 12 || (today.month == 1 && today.day <= 6);
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    return self;
}

+ (UIImage *)flake {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize size = CGSizeMake(8, 8);
        image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 6, 6)] fill];
        }];
    });
    return image;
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
    // Far, middle and near flakes: the nearer ones are larger, faster and fewer
    NSMutableArray *cells = [NSMutableArray new];
    for (int i = 0; i < 3; i++) {
        CAEmitterCell *cell = [CAEmitterCell emitterCell];
        cell.contents = (id)CrystallSnowView.flake.CGImage;
        cell.contentsScale = CrystallSnowView.flake.scale;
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

+ (void)setSnow:(BOOL)on onCell:(UITableViewCell *)cell {
    UIImageView *cap = objc_getAssociatedObject(cell, CSCapKey);
    if (!on) {
        cap.hidden = YES;
        return;
    }
    if (!cap) {
        cap = [[UIImageView alloc] initWithImage:self.cap];
        cap.userInteractionEnabled = NO;
        cap.layer.cornerRadius = 5;
        cap.clipsToBounds = YES;
        objc_setAssociatedObject(cell, CSCapKey, cap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (cap.superview != cell) [cell addSubview:cap];
    // Only on the straight part between the round corners
    CGFloat corner = 14;
    if (@available(iOS 26.0, *)) corner = 24;
    CGRect frame = CGRectMake(corner, -3, MAX(0, cell.bounds.size.width - 2 * corner), 13);
    if (!CGRectEqualToRect(cap.frame, frame)) cap.frame = frame;
    cap.hidden = NO;
}

@end
