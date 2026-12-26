#import <UIKit/UIKit.h>

// OptiFine must not be handed on by anyone else, so its own page opens: the player taps the file there, and
// Crystall makes a version of it. The game's side adds the changes at the first start (Tools.java)
@interface OptiFineInstallViewController : UIViewController

// Scrolls to this Minecraft version on the page; may be nil
@property(nonatomic, copy) NSString *minecraft;

@end
