#import <GameController/GameController.h>
#import <UIKit/UIKit.h>

@class SurfaceViewController;

@interface ControllerInput : NSObject

+ (void)initKeycodeTable;
+ (void)registerControllerCallbacks:(GCController *)controller;
+ (void)unregisterControllerCallbacks:(GCController *)controller;
+ (void)tick;
// The controller at the PC that shows this game (the twelve values of XInput's XINPUT_GAMEPAD); NULL: it is gone. Any thread
+ (void)farButtons:(const uint16_t *)buttons triggers:(const uint8_t *)triggers sticks:(const int16_t *)sticks;

// A short note at the top of the game screen
+ (void)showToast:(NSString *)text in:(SurfaceViewController *)vc seconds:(NSTimeInterval)seconds;

@end
