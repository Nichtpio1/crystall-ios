#import <UIKit/UIKit.h>

@interface LauncherSplitViewController : UISplitViewController
// The button for the sidebar, for a page's bar; nil where the system already shows one
+ (UIBarButtonItem *)sidebarItemFor:(UISplitViewController *)split;

@end
