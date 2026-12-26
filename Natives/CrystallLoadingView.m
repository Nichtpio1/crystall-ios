#import "CrystallLoadingView.h"
#import "CrystallSnow.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"

#include "crystall_join.h"
#include <math.h>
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

static UIFont *CrystallRoundedFont(CGFloat size, UIFontWeight weight) {
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *rounded = [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return rounded ? [UIFont fontWithDescriptor:rounded size:size] : font;
}

// Read by the log thread and the render thread, so they skip all work once loading is over
static atomic_bool loadingActive;
static atomic_bool firstFrameSeen;
static __weak CrystallLoadingView *activeLoadingView;

#pragma mark - Timing curves (the same ones the preview used)

static double CLClamp01(double x) {
    return x < 0 ? 0 : x > 1 ? 1 : x;
}

// A cubic Bézier timing curve through (0,0), (x1,y1), (x2,y2) and (1,1), as in CSS and Core Animation
static double CLBezier(double x1, double y1, double x2, double y2, double x) {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    double t = x;
    for (int i = 0; i < 8; i++) {
        double cx = 3 * x1 * t * (1 - t) * (1 - t) + 3 * x2 * t * t * (1 - t) + t * t * t - x;
        double d = 3 * x1 * (1 - t) * (1 - 3 * t) + 3 * x2 * t * (2 - 3 * t) + 3 * t * t;
        if (fabs(d) < 1e-6) break;
        t = fmin(1, fmax(0, t - cx / d));
    }
    return 3 * y1 * t * (1 - t) * (1 - t) + 3 * y2 * t * t * (1 - t) + t * t * t;
}

static double CLEaseIn(double x) { return CLBezier(0.42, 0, 1, 1, x); }
static double CLEaseOut(double x) { return CLBezier(0, 0, 0.58, 1, x); }

static double CLSpring(double t) {
    if (t <= 0) return 0;
    double z = 0.55, w = 13, wd = w * sqrt(1 - z * z);
    return 1 - exp(-z * w * t) * (cos(wd * t) + z * w / wd * sin(wd * t));
}

// The same "random" numbers every time, so the animation always looks the same
static double CLRandom(double seed) {
    double x = sin(seed * 12.9898 + 78.233) * 43758.5453;
    return x - floor(x);
}

#pragma mark - Colour styles (Settings > General > Loading screen)

typedef struct {
    int background, edge, innerEdge, trail, burst;   // 0xRRGGBB
    int inner[3];
    int shardEdge[2], shardInner[2];                 // top and bottom colour of the shards
} CLStyle;

static const CLStyle CLStyleWhite = {0x111114, 0xF5F5F8, 0xFFFFFF, 0xE6E6EC, 0xFFFFFF, {236, 237, 243}, {0xFFFFFF, 0xA6A8B2}, {0xFFFFFF, 0xC4C6CF}};
static const CLStyle CLStyleIce = {0x0B1015, 0xDEF6FF, 0xE1F8FF, 0xBEE8FF, 0xD7F5FF, {118, 212, 255}, {0xF1FBFF, 0x6CC6EE}, {0xE8FAFF, 0x4FB8E8}};
static const CLStyle CLStylePink = {0x111114, 0xF5F0FA, 0xFFE2FC, 0xEBE6F0, 0xFFFFFF, {238, 118, 222}, {0xFFFFFF, 0xB6B0C4}, {0xFFD0F4, 0xE05CC8}};

static CLStyle CLStyleNamed(NSString *name) {
    if ([name isKindOfClass:NSString.class]) {
        if ([name isEqualToString:@"ice"]) return CLStyleIce;
        if ([name isEqualToString:@"pink"]) return CLStylePink;
    }
    return CLStyleWhite;
}

static UIColor *CLHex(int rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:alpha];
}

#pragma mark - The crystal: a wire cube with a solid cube inside, built by shards that swirl in

typedef struct { double x, y, z; } CLPoint3;

typedef struct {
    int edge;                      // which edge of CLBuild this shard becomes, or -1 for the inner cube
    double arrive, dur;            // when it lands and how long it flies
    double angle, far, sweep;      // where it starts and how far it swirls around
    double size, spin;
} CLPiece;

typedef struct {
    double angle, reach, width, delay, dur;
} CLStreak;

static const int CLVertices[8][3] = {{-1, -1, -1}, {1, -1, -1}, {1, 1, -1}, {-1, 1, -1}, {-1, -1, 1}, {1, -1, 1}, {1, 1, 1}, {-1, 1, 1}};
static const int CLFaces[6][4] = {{0, 1, 2, 3}, {5, 4, 7, 6}, {4, 0, 3, 7}, {1, 5, 6, 2}, {4, 5, 1, 0}, {3, 2, 6, 7}};
// The order the edges are built in: bottom square, the four uprights, top square
static const int CLBuild[12][2] = {{2, 3}, {3, 7}, {7, 6}, {6, 2}, {3, 0}, {2, 1}, {6, 5}, {7, 4}, {0, 1}, {1, 5}, {5, 4}, {4, 0}};
static const double CLPitch = 0.6155;
static const double CLLight[3] = {-0.42, -0.78, -0.46};
static const double CLComplete = 2.3;   // seconds until the last shard is in
static const int CLPieceCount = 18;
static const int CLStreakCount = 12;

static CLPoint3 CLTurn(const int v[3], double yaw, double size) {
    double cy = cos(yaw), sy = sin(yaw), cp = cos(CLPitch), sp = sin(CLPitch);
    double x = v[0] * cy + v[2] * sy, z = -v[0] * sy + v[2] * cy, y = v[1];
    return (CLPoint3){x * size, (y * cp - z * sp) * size, (y * sp + z * cp) * size};
}

static CGPoint CLProject(CLPoint3 q, CGPoint centre) {
    double f = 700 / (700 + q.z);
    return CGPointMake(centre.x + q.x * f, centre.y + q.y * f);
}

static CGPoint CLPieceAt(CLPiece piece, double u, CGPoint target, double maxR) {
    double e = CLEaseIn(u), r = piece.far * maxR * (1 - e), angle = piece.angle + piece.sweep * e;
    return CGPointMake(target.x + cos(angle) * r, target.y + sin(angle) * r);
}

static CAShapeLayer *CLLineLayer(UIColor *color) {
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.fillColor = nil;
    layer.strokeColor = color.CGColor;
    layer.lineCap = kCALineCapRound;
    layer.lineJoin = kCALineJoinRound;
    return layer;
}

@interface CrystallCrystalView : UIView
@property(nonatomic, weak) UIView *anchor;   // the crystal is drawn at the centre of this view
@property(nonatomic) CGFloat sizeScale;      // 1 on iPad, smaller on iPhone
- (instancetype)initWithFrame:(CGRect)frame styleName:(NSString *)styleName;
- (void)step;
@end

// CADisplayLink keeps its target alive, so it gets this stand-in instead of the view
@interface CrystallDisplayLinkProxy : NSObject
@property(nonatomic, weak) CrystallCrystalView *target;
@end

@implementation CrystallDisplayLinkProxy
- (void)tick:(CADisplayLink *)link {
    [self.target step];
}
@end

@implementation CrystallCrystalView {
    CLStyle _style;
    CLPiece _pieces[18];
    CLStreak _streaks[12];
    CAShapeLayer *_backEdges, *_frontEdges;
    NSArray<CAShapeLayer *> *_faces, *_trailsNew, *_trailsOld, *_streakLayers;
    NSArray<CAGradientLayer *> *_shards;
    CADisplayLink *_link;
    CFTimeInterval _start;
    BOOL _still;   // Reduce Motion: show the finished crystal, without turning
    BOOL _intro;   // shards and the burst still have to be drawn
}

- (instancetype)initWithFrame:(CGRect)frame styleName:(NSString *)styleName {
    self = [super initWithFrame:frame];
    self.userInteractionEnabled = NO;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.sizeScale = 1;
    _style = CLStyleNamed(styleName);
    _still = UIAccessibilityIsReduceMotionEnabled();
    _intro = !_still;

    for (int i = 0; i < CLPieceCount; i++) {
        BOOL edge = i < 12;
        _pieces[i] = (CLPiece){
            .edge = edge ? i : -1,
            .arrive = edge ? 0.85 + i * 0.085 : 1.9 + (i - 12) * 0.07,
            .dur = 0.72 + CLRandom(i + 81) * 0.16,
            .angle = i * 2.39996 + CLRandom(i + 1) * 0.4,
            .far = 0.72 + CLRandom(i + 21) * 0.32,
            .sweep = 2.0 + CLRandom(i + 41) * 0.9,
            .size = edge ? 7 + CLRandom(i + 101) * 4 : 8 + CLRandom(i + 101) * 5,
            .spin = CLRandom(i + 121) * 6
        };
    }
    for (int i = 0; i < CLStreakCount; i++) {
        _streaks[i] = (CLStreak){
            .angle = i * M_PI / 6 + (CLRandom(i + 40) - 0.5) * 0.4,
            .reach = 150 + CLRandom(i + 41) * 130,
            .width = 2.5 + CLRandom(i + 42) * 1.5,
            .delay = CLRandom(i + 43) * 0.08,
            .dur = 0.7 + CLRandom(i + 44) * 0.2
        };
    }

    // Back to front: burst, back edges, inner cube, front edges, then the shards with their trails
    NSMutableArray *streakLayers = [NSMutableArray new];
    for (int i = 0; i < CLStreakCount; i++) {
        CAShapeLayer *layer = CLLineLayer(CLHex(_style.burst, 1));
        layer.hidden = YES;
        [self.layer addSublayer:layer];
        [streakLayers addObject:layer];
    }
    _streakLayers = streakLayers;

    _backEdges = CLLineLayer(CLHex(_style.edge, 0.3));
    [self.layer addSublayer:_backEdges];
    NSMutableArray *faces = [NSMutableArray new];
    for (int i = 0; i < 6; i++) {
        CAShapeLayer *face = [CAShapeLayer layer];
        face.lineJoin = kCALineJoinRound;
        face.hidden = YES;
        [self.layer addSublayer:face];
        [faces addObject:face];
    }
    _faces = faces;
    _frontEdges = CLLineLayer(CLHex(_style.edge, 1));
    [self.layer addSublayer:_frontEdges];

    NSMutableArray *trailsNew = [NSMutableArray new], *trailsOld = [NSMutableArray new], *shards = [NSMutableArray new];
    for (int i = 0; i < CLPieceCount; i++) {
        CAShapeLayer *older = CLLineLayer(CLHex(_style.trail, 1));
        CAShapeLayer *newer = CLLineLayer(CLHex(_style.trail, 1));
        older.hidden = newer.hidden = YES;
        [self.layer addSublayer:older];
        [self.layer addSublayer:newer];
        [trailsOld addObject:older];
        [trailsNew addObject:newer];

        // A diamond with a top-to-bottom gradient; turning and shrinking happen in its transform
        CGFloat size = _pieces[i].size;
        const int *colors = _pieces[i].edge >= 0 ? _style.shardEdge : _style.shardInner;
        CAGradientLayer *shard = [CAGradientLayer layer];
        shard.bounds = CGRectMake(0, 0, size * 1.1, size * 2);
        shard.colors = @[(id)CLHex(colors[0], 1).CGColor, (id)CLHex(colors[1], 1).CGColor];
        shard.startPoint = CGPointMake(0.5, 0);
        shard.endPoint = CGPointMake(0.5, 1);
        CAShapeLayer *mask = [CAShapeLayer layer];
        UIBezierPath *diamond = [UIBezierPath bezierPath];
        [diamond moveToPoint:CGPointMake(size * 0.55, 0)];
        [diamond addLineToPoint:CGPointMake(size * 1.1, size)];
        [diamond addLineToPoint:CGPointMake(size * 0.55, size * 2)];
        [diamond addLineToPoint:CGPointMake(0, size)];
        [diamond closePath];
        mask.path = diamond.CGPath;
        shard.mask = mask;
        shard.hidden = YES;
        [self.layer addSublayer:shard];
        [shards addObject:shard];
    }
    _trailsNew = trailsNew;
    _trailsOld = trailsOld;
    _shards = shards;
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && !_link) {
        // The build starts when the screen is really shown; with Reduce Motion it is already done
        _start = CACurrentMediaTime() - (_still ? CLComplete + 1.5 : 0);
        CrystallDisplayLinkProxy *proxy = [CrystallDisplayLinkProxy new];
        proxy.target = self;
        _link = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)];
        _link.preferredFramesPerSecond = 60;
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [self step];
    } else if (!self.window) {
        [_link invalidate];
        _link = nil;
    }
}

- (void)dealloc {
    [_link invalidate];
}

- (UIBezierPath *)trailOf:(CLPiece)piece from:(double)u0 to:(double)u1 target:(CGPoint)target maxR:(double)maxR {
    UIBezierPath *path = [UIBezierPath bezierPath];
    u0 = fmax(0, u0);
    u1 = fmax(0, u1);
    for (int k = 0; k <= 5; k++) {
        CGPoint p = CLPieceAt(piece, u0 + (u1 - u0) * k / 5.0, target, maxR);
        if (k == 0) [path moveToPoint:p]; else [path addLineToPoint:p];
    }
    return path;
}

- (void)step {
    UIView *anchor = self.anchor;
    if (!anchor || !self.window) return;
    double t = CACurrentMediaTime() - _start;
    double turnTime = _still ? 0 : t;
    CGFloat s = self.sizeScale;
    CGPoint c = [anchor convertPoint:CGPointMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds)) toView:self];
    if (!_still) {
        // floats gently once it is complete
        double rest = CLClamp01((t - CLComplete) / 0.8);
        c.y -= 4 * s * rest * sin(2 * M_PI * fmax(0, t - CLComplete) / 3.4);
    }
    double maxR = hypot(self.bounds.size.width, self.bounds.size.height) / 2;

    CLPoint3 outer3[8];
    CGPoint outer[8];
    for (int v = 0; v < 8; v++) {
        outer3[v] = CLTurn(CLVertices[v], 0.785 - 0.32 * turnTime, 54 * s);
        outer[v] = CLProject(outer3[v], c);
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    // Edges grow out of the spot where their shard landed; the ones at the back are dimmer
    UIBezierPath *back = [UIBezierPath bezierPath], *front = [UIBezierPath bezierPath];
    for (int i = 0; i < 12; i++) {
        double grown = CLEaseOut(CLClamp01((t - _pieces[i].arrive) / 0.24));
        if (grown <= 0) continue;
        int a = CLBuild[i][0], b = CLBuild[i][1];
        CGPoint m = CGPointMake((outer[a].x + outer[b].x) / 2, (outer[a].y + outer[b].y) / 2);
        UIBezierPath *path = (outer3[a].z + outer3[b].z) / 2 > 54 * s * 0.25 ? back : front;
        [path moveToPoint:CGPointMake(m.x + (outer[a].x - m.x) * grown, m.y + (outer[a].y - m.y) * grown)];
        [path addLineToPoint:CGPointMake(m.x + (outer[b].x - m.x) * grown, m.y + (outer[b].y - m.y) * grown)];
    }
    _backEdges.path = back.CGPath;
    _frontEdges.path = front.CGPath;
    _backEdges.lineWidth = _frontEdges.lineWidth = 3 * s;

    // The inner cube grows a step with every shard that reaches the middle
    double inner = 0;
    for (int i = 12; i < CLPieceCount; i++) inner += CLSpring(t - _pieces[i].arrive) / 6;
    double visible = fmin(1, inner * 2.5);
    CLPoint3 inner3[8];
    for (int v = 0; v < 8; v++) inner3[v] = CLTurn(CLVertices[v], 0.785 + 0.75 * turnTime, 27 * s * inner);
    double lightLength = sqrt(CLLight[0] * CLLight[0] + CLLight[1] * CLLight[1] + CLLight[2] * CLLight[2]);
    for (int f = 0; f < 6; f++) {
        CAShapeLayer *face = _faces[f];
        double nx = 0, ny = 0, nz = 0;   // the cube is centred on 0, so the face centre is its outward direction
        for (int k = 0; k < 4; k++) {
            CLPoint3 p = inner3[CLFaces[f][k]];
            nx += p.x; ny += p.y; nz += p.z;
        }
        double length = sqrt(nx * nx + ny * ny + nz * nz);
        if (inner <= 0.001 || length <= 0 || nz / length >= 0) {
            face.hidden = YES;
            continue;
        }
        nx /= length; ny /= length; nz /= length;
        double light = 0.36 + 0.74 * fmax(0, (nx * CLLight[0] + ny * CLLight[1] + nz * CLLight[2]) / lightLength);
        UIBezierPath *path = [UIBezierPath bezierPath];
        for (int k = 0; k < 4; k++) {
            CGPoint p = CLProject(inner3[CLFaces[f][k]], c);
            if (k == 0) [path moveToPoint:p]; else [path addLineToPoint:p];
        }
        [path closePath];
        face.hidden = NO;
        face.path = path.CGPath;
        face.fillColor = [UIColor colorWithRed:fmin(255, round(_style.inner[0] * light)) / 255.0
                                         green:fmin(255, round(_style.inner[1] * light)) / 255.0
                                          blue:fmin(255, round(_style.inner[2] * light)) / 255.0
                                         alpha:0.97 * visible].CGColor;
        face.strokeColor = CLHex(_style.innerEdge, 0.6 * visible).CGColor;
        face.lineWidth = 1.5 * s;
    }

    if (_intro) {
        // Shards in flight, each with a thin trail showing the swirl
        for (int i = 0; i < CLPieceCount; i++) {
            CLPiece piece = _pieces[i];
            CAGradientLayer *shard = _shards[i];
            CAShapeLayer *newer = _trailsNew[i], *older = _trailsOld[i];
            double u = (t - (piece.arrive - piece.dur)) / piece.dur;
            if (u <= 0 || u >= 1) {
                shard.hidden = newer.hidden = older.hidden = YES;
                continue;
            }
            CGPoint target = c;
            if (piece.edge >= 0) {
                int a = CLBuild[piece.edge][0], b = CLBuild[piece.edge][1];
                target = CGPointMake((outer[a].x + outer[b].x) / 2, (outer[a].y + outer[b].y) / 2);
            }
            double fadeIn = CLClamp01(u / 0.15), shrink = 1 - CLClamp01((u - 0.86) / 0.14);
            newer.path = [self trailOf:piece from:u - 0.08 to:u target:target maxR:maxR].CGPath;
            older.path = [self trailOf:piece from:u - 0.16 to:u - 0.08 target:target maxR:maxR].CGPath;
            newer.opacity = 0.32 * fadeIn;
            older.opacity = 0.14 * fadeIn;
            newer.lineWidth = 2.2 * s;
            older.lineWidth = 1.6 * s;
            newer.hidden = older.hidden = NO;
            shard.position = CLPieceAt(piece, u, target, maxR);
            shard.transform = CATransform3DScale(CATransform3DMakeRotation(piece.spin + 7 * u, 0, 0, 1), s * shrink, s * shrink, 1);
            shard.opacity = fadeIn;
            shard.hidden = NO;
        }
        // One short burst of streaks when the crystal is complete
        for (int i = 0; i < CLStreakCount; i++) {
            CLStreak streak = _streaks[i];
            CAShapeLayer *layer = _streakLayers[i];
            double u = (t - CLComplete - streak.delay) / streak.dur;
            if (u <= 0 || u >= 1) {
                layer.hidden = YES;
                continue;
            }
            double head = CLEaseOut(CLClamp01(u / 0.7)), tail = CLEaseOut(CLClamp01((u - 0.25) / 0.75));
            UIBezierPath *path = [UIBezierPath bezierPath];
            for (int k = 0; k <= 12; k++) {
                double v = tail + (head - tail) * k / 12.0, r = (95 + streak.reach * v) * s, angle = streak.angle - 0.35 * v;
                CGPoint p = CGPointMake(c.x + cos(angle) * r, c.y + sin(angle) * r);
                if (k == 0) [path moveToPoint:p]; else [path addLineToPoint:p];
            }
            layer.path = path.CGPath;
            layer.lineWidth = streak.width * s * (1 - 0.4 * u);
            layer.opacity = 0.8 * (u > 0.5 ? 1 - (u - 0.5) / 0.5 : 1);
            layer.hidden = NO;
        }
        if (t > CLComplete + 1.2) {
            _intro = NO;
            for (CALayer *layer in _shards) layer.hidden = YES;
            for (CALayer *layer in _trailsNew) layer.hidden = YES;
            for (CALayer *layer in _trailsOld) layer.hidden = YES;
            for (CALayer *layer in _streakLayers) layer.hidden = YES;
        }
    }
    [CATransaction commit];
}

@end

#pragma mark - Progress bar

@interface CrystallLoadingTrack : UIView
@property(nonatomic) CGFloat progress;
@property(nonatomic) UIView *fill;
@end

@implementation CrystallLoadingTrack

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    self.layer.cornerRadius = 3;
    self.clipsToBounds = YES;
    self.fill = [[UIView alloc] initWithFrame:CGRectZero];
    self.fill.backgroundColor = CLHex(0xF2F2F5, 1);
    self.fill.layer.cornerRadius = 3;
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
@property(nonatomic) CrystallCrystalView *crystal;
@property(nonatomic) UIView *crystalBox;
@property(nonatomic) UIStackView *stack;
@property(nonatomic) NSLayoutConstraint *crystalWidth;
@property(nonatomic) NSLayoutConstraint *crystalHeight;
@property(nonatomic) NSLayoutConstraint *tipBottom;
@property(nonatomic) CGFloat uiScale;
@property(nonatomic) BOOL shown;
@property(nonatomic) UILabel *titleLabel;
@property(nonatomic) UILabel *subtitleLabel;
@property(nonatomic) UILabel *statusLabel;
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
    NSString *styleName = getPrefObject(@"general.loading_style");
    self.backgroundColor = CLHex(CLStyleNamed(styleName).background, 1);
    self.startTime = CACurrentMediaTime();
    self.tipIndex = arc4random_uniform((uint32_t)CrystallTipCount);

    // The crystal is drawn over the whole screen (the shards fly in from the edges), centred on crystalBox
    self.crystal = [[CrystallCrystalView alloc] initWithFrame:self.bounds styleName:styleName];
    [self addSubview:self.crystal];
    if (CrystallSnowView.event) [self addSubview:[[CrystallSnowView alloc] initWithFrame:self.bounds]];
    self.crystalBox = [[UIView alloc] initWithFrame:CGRectZero];
    self.crystalBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.crystalBox.userInteractionEnabled = NO;
    self.crystal.anchor = self.crystalBox;

    self.titleLabel = [self labelWithFont:CrystallRoundedFont(30, UIFontWeightBold) color:UIColor.whiteColor];
    self.subtitleLabel = [self labelWithFont:[UIFont systemFontOfSize:17 weight:UIFontWeightMedium] color:[UIColor colorWithWhite:1 alpha:0.55]];
    self.statusLabel = [self labelWithFont:[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold] color:[UIColor colorWithWhite:1 alpha:0.85]];
    self.tipLabel = [self labelWithFont:[UIFont systemFontOfSize:15] color:[UIColor colorWithWhite:1 alpha:0.5]];

    self.titleLabel.text = [self profileName];
    self.subtitleLabel.text = [self versionTextFrom:metadata];

    self.track = [[CrystallLoadingTrack alloc] initWithFrame:CGRectZero];
    self.track.translatesAutoresizingMaskIntoConstraints = NO;
    self.track.progress = CrystallStageProgress(CrystallLoadingStagePreparing);

    self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.crystalBox, self.titleLabel, self.subtitleLabel, self.track, self.statusLabel]];
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.alignment = UIStackViewAlignmentCenter;
    self.stack.spacing = 10;
    [self.stack setCustomSpacing:4 afterView:self.titleLabel];
    [self addSubview:self.stack];
    [self addSubview:self.tipLabel];

    self.crystalWidth = [self.crystalBox.widthAnchor constraintEqualToConstant:200];
    self.crystalHeight = [self.crystalBox.heightAnchor constraintEqualToConstant:200];
    self.tipBottom = [self.tipLabel.bottomAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.bottomAnchor constant:-24];
    NSLayoutConstraint *trackWidth = [self.track.widthAnchor constraintEqualToConstant:340];
    trackWidth.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        self.crystalWidth, self.crystalHeight,

        [self.stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [self.stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor constant:-8],
        [self.stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:32],
        [self.stack.trailingAnchor constraintLessThanOrEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-32],

        trackWidth,
        [self.track.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor constant:-64],
        [self.track.heightAnchor constraintEqualToConstant:6],

        [self.tipLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        self.tipBottom,
        [self.tipLabel.widthAnchor constraintLessThanOrEqualToConstant:600],
        [self.tipLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:40],
        [self.tipLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-40],
    ]];
    [self applyScaleForSize:frame.size];

    // The texts fade in while the crystal is being built
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        self.stack.alpha = 0;
        self.tipLabel.alpha = 0;
    }

    [self updateStatus];
    [self showTip];

    __weak CrystallLoadingView *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf tick];
    }];

    activeLoadingView = self;
    atomic_store(&firstFrameSeen, false);
    atomic_store(&loadingActive, true);
    return self;
}

// Everything shrinks on small screens: 1 on iPad, about 0.6 on an iPhone in landscape
- (void)applyScaleForSize:(CGSize)size {
    if (size.width <= 0 || size.height <= 0) return;
    CGFloat ui = MAX(0.55, MIN(1, MIN(size.width / 700, size.height / 640)));
    if (fabs(ui - self.uiScale) < 0.001) return;
    self.uiScale = ui;
    self.crystal.sizeScale = ui;
    self.crystalWidth.constant = round(200 * ui);
    self.crystalHeight.constant = round(200 * ui);
    [self.stack setCustomSpacing:round(26 * ui) afterView:self.crystalBox];
    [self.stack setCustomSpacing:round(26 * ui) afterView:self.subtitleLabel];
    [self.stack setCustomSpacing:round(12 * ui) afterView:self.track];
    self.titleLabel.font = CrystallRoundedFont(MAX(18, 30 * ui), UIFontWeightBold);
    self.subtitleLabel.font = [UIFont systemFontOfSize:MAX(12, 17 * ui) weight:UIFontWeightMedium];
    self.statusLabel.font = [UIFont monospacedDigitSystemFontOfSize:MAX(12, 15 * ui) weight:UIFontWeightSemibold];
    self.tipLabel.font = [UIFont systemFontOfSize:MAX(11, 15 * ui)];
    self.tipBottom.constant = -round(24 * ui);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window || self.shown) return;
    self.shown = YES;
    if (self.stack.alpha < 1) {
        [UIView animateWithDuration:0.45 delay:0.4 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self.stack.alpha = 1;
            self.tipLabel.alpha = 1;
        } completion:nil];
    }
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
    else if ([lower containsString:@"cleanroom"]) {
        loader = @"Cleanroom";
        minecraft = @"1.12.2";
    }
    else if ([lower containsString:@"optifine"]) loader = @"OptiFine";
    NSString *text = minecraft.length > 0 ? [NSString stringWithFormat:localize(@"loading.minecraft", nil), minecraft] : @"";
    if (loader) text = text.length > 0 ? [NSString stringWithFormat:@"%@ · %@", text, loader] : loader;
    return text;
}

- (void)layoutSubviews {
    // New size (for example the iPhone turned): scale first, so this layout pass already uses it
    [self applyScaleForSize:self.bounds.size];
    [super layoutSubviews];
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

- (void)advanceToStage:(NSInteger)stage mods:(NSInteger)mods {
    if (self.finishing) return;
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
    CrystallJoinNoteLog(text);
    if (!text || !atomic_load(&loadingActive)) return;
    NSInteger stage = -1, mods = -1;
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
    if (stage < 0 && mods < 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [activeLoadingView advanceToStage:stage mods:mods];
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

#pragma mark - The crystal as an icon (sidebar, default profile picture)

UIImage *CrystallCrystalIcon(CGFloat size) {
    CLStyle style = CLStyleNamed(getPrefObject(@"general.loading_style"));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        CGContextSetLineCap(c, kCGLineCapRound);
        CGContextSetLineJoin(c, kCGLineJoinRound);
        CGPoint centre = CGPointMake(size / 2, size / 2 + size * 0.01);
        double outer = size * 0.255, inner = outer * 0.52;
        double outerYaw = 0.5, innerYaw = 1.45;
        CGFloat line = MAX(1.0, size * 0.042);

        CLPoint3 o[8], n[8];
        CGPoint op[8], np[8];
        for (int i = 0; i < 8; i++) {
            o[i] = CLTurn(CLVertices[i], outerYaw, outer);
            op[i] = CLProject(o[i], centre);
            n[i] = CLTurn(CLVertices[i], innerYaw, inner);
            np[i] = CLProject(n[i], centre);
        }

        // Blocks cannot capture C arrays: go through a pointer
        const CGPoint *ends = op;
        void (^edge)(int, UIColor *, CGFloat) = ^(int e, UIColor *color, CGFloat width) {
            CGContextSetStrokeColorWithColor(c, color.CGColor);
            CGContextSetLineWidth(c, width);
            CGContextMoveToPoint(c, ends[CLBuild[e][0]].x, ends[CLBuild[e][0]].y);
            CGContextAddLineToPoint(c, ends[CLBuild[e][1]].x, ends[CLBuild[e][1]].y);
            CGContextStrokePath(c);
        };
        BOOL back[12];
        for (int e = 0; e < 12; e++) {
            back[e] = (o[CLBuild[e][0]].z + o[CLBuild[e][1]].z) / 2 > outer * 0.25;
        }

        // Back edges, faint, behind the inner cube
        for (int e = 0; e < 12; e++) {
            if (back[e]) edge(e, CLHex(style.edge, 0.32), line * 0.8);
        }

        // The solid inner cube: only the faces that point at the viewer, lit like on the loading screen
        double lightLength = sqrt(CLLight[0] * CLLight[0] + CLLight[1] * CLLight[1] + CLLight[2] * CLLight[2]);
        for (int f = 0; f < 6; f++) {
            double nx = 0, ny = 0, nz = 0;
            for (int k = 0; k < 4; k++) {
                nx += n[CLFaces[f][k]].x; ny += n[CLFaces[f][k]].y; nz += n[CLFaces[f][k]].z;
            }
            double length = sqrt(nx * nx + ny * ny + nz * nz);
            if (length <= 0 || nz / length >= 0) continue;
            nx /= length; ny /= length; nz /= length;
            double light = 0.36 + 0.74 * fmax(0, (nx * CLLight[0] + ny * CLLight[1] + nz * CLLight[2]) / lightLength);
            UIColor *fill = [UIColor colorWithRed:fmin(255, round(style.inner[0] * light)) / 255.0
                                            green:fmin(255, round(style.inner[1] * light)) / 255.0
                                             blue:fmin(255, round(style.inner[2] * light)) / 255.0 alpha:1];
            CGContextMoveToPoint(c, np[CLFaces[f][0]].x, np[CLFaces[f][0]].y);
            for (int k = 1; k < 4; k++) CGContextAddLineToPoint(c, np[CLFaces[f][k]].x, np[CLFaces[f][k]].y);
            CGContextClosePath(c);
            CGContextSetFillColorWithColor(c, fill.CGColor);
            CGContextSetStrokeColorWithColor(c, CLHex(style.innerEdge, 0.6).CGColor);
            CGContextSetLineWidth(c, line * 0.45);
            CGContextDrawPath(c, kCGPathFillStroke);
        }

        // Front edges with a thin dark outline, so the crystal also stands out on light backgrounds
        for (int e = 0; e < 12; e++) {
            if (!back[e]) edge(e, CLHex(style.background, 0.55), line * 1.9);
        }
        for (int e = 0; e < 12; e++) {
            if (!back[e]) edge(e, CLHex(style.edge, 1), line);
        }
    }];
}
