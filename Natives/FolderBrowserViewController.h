#import <UIKit/UIKit.h>

// Crystall's own window for a folder that a mod or Minecraft asks to open
// (e.g. a music folder): shows what is in it and lets you import files,
// instead of switching to the Files app.
@interface FolderBrowserViewController : UITableViewController

- (instancetype)initWithPath:(NSString *)path highlight:(NSString *)fileName;

// Opens the window over whatever is on screen. A file opens its folder with the
// file highlighted. Main thread only. Returns NO if the path is not on this device.
+ (BOOL)presentForPath:(NSString *)pathOrFileURL;

@end
