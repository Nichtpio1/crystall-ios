#import <UIKit/UIKit.h>

// Lets a game controller drive the launcher: the sidebar, Home, Mods & more, every list and
// settings page, menus and alerts, and the Java window of "Execute .jar".
// It reads the controller every frame and never installs handlers (the game's input code owns
// those), and it only acts while the launcher is on screen, never during the game.
@interface CrystallControllerNav : NSObject
+ (void)start;
// A controller was used recently and the screen has not been touched since
+ (BOOL)isActive;
@end
