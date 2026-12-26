#import <UIKit/UIKit.h>

// Worlds in iCloud Drive: a folder the player chose once on each device. A world that is switched on is put there as a
// zip whenever it changed, and is taken from there when another device has played it since.
@interface CrystallCloud : UITableViewController

+ (void)openFrom:(UIViewController *)presenter;

// Called on the main thread when something on the page or on Home changed
@property(class, nonatomic, copy) void (^changed)(void);

// What it does right now, for Home; nil when there is nothing to tell
+ (NSString *)line;

// Looks for changes on both sides
+ (void)sync;

// No world is replaced while a game runs
+ (void)gameStarts;

// After the game, before the app ends: puts what was played into the folder. Waits, but not longer than iOS allows
+ (void)saveAfterGame;

@end
