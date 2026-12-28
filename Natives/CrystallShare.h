#import <UIKit/UIKit.h>

// "Let others watch": the code of the invitation, who watches the game here, and a button to remove them.
// While somebody is invited and a game runs, a small eye above the game opens the same page. Only this device shows
// any of it: what goes to the others is the game's picture alone
@interface CrystallShare : UITableViewController
+ (void)openFrom:(UIViewController *)presenter;
@end
