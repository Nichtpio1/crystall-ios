#import <UIKit/UIKit.h>

@class SurfaceViewController;

// iPad features around the launcher and the game:
// - drop .jar mods, resource packs and shader packs onto the launcher (from Files, Split View)
// - a warning before playing while the iPad is hot or in Low Power Mode
// - in-game notes when the iPad's battery runs low or it gets hot
@interface CrystallDeviceExtras : NSObject

// Lets files be dropped onto the launcher's window content
+ (void)installDropTargetOn:(UIViewController *)viewController;

// Calls play now, or after the player saw the heat / Low Power Mode warning (once per app run)
+ (void)confirmPlayFrom:(UIViewController *)presenter play:(void (^)(void))play;

// Starts watching battery and heat while the game runs
+ (void)startGameWatchIn:(SurfaceViewController *)surface;

// A short note at the top of a view, gone after a few seconds
+ (void)toast:(NSString *)text in:(UIView *)view;

@end
