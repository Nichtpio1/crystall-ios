#import <GameController/GameController.h>
#import <UIKit/UIKit.h>

@class SurfaceViewController;

@interface ControllerInput : NSObject

+ (void)initKeycodeTable;
+ (void)registerControllerCallbacks:(GCController *)controller;
+ (void)unregisterControllerCallbacks:(GCController *)controller;
+ (void)tick;

// A short note at the top of the game screen
+ (void)showToast:(NSString *)text in:(SurfaceViewController *)vc seconds:(NSTimeInterval)seconds;

@end
