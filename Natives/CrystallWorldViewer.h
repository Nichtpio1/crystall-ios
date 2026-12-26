#import <UIKit/UIKit.h>

// Flies through the saved worlds in 3D without starting the game: a WebGL page (worldview.html), which needs no JIT
// for the app. It only ever reads the worlds.
@interface CrystallWorldViewer : UIViewController
+ (void)presentFrom:(UIViewController *)presenter;
// {state: on, off, busy or no (the profile has no Fabric), profile}: whether servers one plays on are kept for it
+ (NSDictionary *)keepsServers;
@end
