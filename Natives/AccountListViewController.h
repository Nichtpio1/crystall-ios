#import <UIKit/UIKit.h>

@interface AccountListViewController: UITableViewController<UIPopoverPresentationControllerDelegate>


@property (nonatomic, copy) void (^whenDelete)(NSString* name);
@property(nonatomic, copy) void (^whenItemSelected)();
@property(nonatomic, copy) void (^whenClosed)(void); // after an account was chosen and the list is gone
@property(nonatomic) BOOL signInAtOnce; // with Microsoft, once the list is there

@end
