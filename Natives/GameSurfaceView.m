#import "GameSurfaceView.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "utils.h"

@interface GameSurfaceView()
@end

@implementation GameSurfaceView

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.layer.drawsAsynchronously = YES;
    self.layer.opaque = YES;

    return self;
}

+ (Class)layerClass {
    // RENDERER is the renderer this launch really uses (see rendererForLaunch), which can differ
    // from the profile's choice.
    const char *renderer = getenv("RENDERER");
    NSString *name = renderer ? @(renderer) : [PLProfiles resolveKeyForCurrentProfile:@"renderer"];
    if ([name hasPrefix:@"libOSMesa"]) {
        return CALayer.class;
    } else {
        return CAMetalLayer.class;
    }
}

@end
