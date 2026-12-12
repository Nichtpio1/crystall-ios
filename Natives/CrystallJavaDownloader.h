#import <UIKit/UIKit.h>

// Crystall ships without Java to stay small. Each Java version is downloaded once, the first
// time a game needs it (or from Settings > Java), and then kept on the device for good.
@interface CrystallJavaDownloader : NSObject

// Calls ready on the main thread when the Java the launcher will pick is installed (right away
// if it already was); shows an error and does not call it when the download fails.
+ (void)ensureJavaForMetadata:(NSDictionary *)metadata from:(UIViewController *)presenter ready:(void (^)(void))ready;

// Whether this Java version (8, 17, 21, 25) is on the device
+ (BOOL)isInstalled:(int)version;

@end

// Settings > Java > Download Java: the versions, to fetch them ahead of time
@interface CrystallJavaDownloadViewController : UITableViewController
@end
