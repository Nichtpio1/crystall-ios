#import <UIKit/UIKit.h>

#define sidebarNavController ((UINavigationController *)self.splitViewController.viewControllers[0])
#define sidebarViewController ((LauncherMenuViewController *)sidebarNavController.viewControllers[0])

@interface LauncherMenuCustomItem : NSObject
@property(nonatomic) NSString *title, *imageName;
@property(nonatomic, copy) void (^action)(void);
@property(nonatomic) NSArray<UIViewController *> *vcArray;
@end

@interface LauncherMenuViewController : UITableViewController

@property NSString* listPath;
@property(nonatomic) UIButton *accountButton;
@property(nonatomic) UIBarButtonItem *accountBtnItem;
@property(nonatomic) BOOL isInitialVc;

- (void)restoreHighlightedSelection;
// The row whose page is of this class (Settings moves down when the games are in the sidebar), or NSNotFound
- (NSInteger)rowShowing:(Class)pageClass;
- (void)selectAccount:(UIButton *)sender;
- (void)signInAgain; // the list of accounts, with Microsoft's page over it
- (void)updateAccountInfo;
- (UIBarButtonItem *)drawAccountButton;

@end
