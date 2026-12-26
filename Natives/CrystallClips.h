#import <UIKit/UIKit.h>

// In the game's menu: keeps the last 30 seconds of the game at hand and saves them to Photos. Off until it is switched on
@interface CrystallClips : NSObject

// The game is on screen: starts by itself when it was on the last time
+ (void)gameAppears:(UIViewController *)game;

// The switch for the full frame rate was changed while the game runs
+ (void)rateChanged;

// "Clips" in the menu
+ (void)openFrom:(UIViewController *)game;

@end
