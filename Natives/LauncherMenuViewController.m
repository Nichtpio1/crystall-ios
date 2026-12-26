#import <objc/runtime.h>
#import "authenticator/BaseAuthenticator.h"
#import "LauncherSplitViewController.h"
#import "CrystallLoadingView.h"
#import "CrystallGames.h"
#import "AccountAvatar.h"
#import "AccountListViewController.h"
#import "AFNetworking.h"
#import "ALTServerConnection.h"
#import "ContentBrowserViewController.h"
#import "CrystallShortcuts.h"
#import "LauncherNavigationController.h"
#import "LauncherMenuViewController.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"
#import "LauncherProfilesViewController.h"
#import "PLProfiles.h"
#import "UIButton+AFNetworking.h"
#import "UIImageView+AFNetworking.h"
#import "UIKit+hook.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

#include <dlfcn.h>

@implementation LauncherMenuCustomItem

+ (LauncherMenuCustomItem *)title:(NSString *)title imageName:(NSString *)imageName action:(id)action {
    LauncherMenuCustomItem *item = [[LauncherMenuCustomItem alloc] init];
    item.title = title;
    item.imageName = imageName;
    item.action = action;
    return item;
}

+ (LauncherMenuCustomItem *)vcClass:(Class)class {
    id vc = [class new];
    LauncherMenuCustomItem *item = [[LauncherMenuCustomItem alloc] init];
    item.title = [vc title];
    item.imageName = [vc imageName];
    // View controllers are put into an array to keep its state
    item.vcArray = @[vc];
    return item;
}

@end

@interface LauncherMenuViewController()
@property(nonatomic) NSMutableArray<LauncherMenuCustomItem*> *options;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) int lastSelectedIndex;
@end

@implementation LauncherMenuViewController

#define contentNavigationController ((LauncherNavigationController *)self.splitViewController.viewControllers[1])

- (void)viewDidLoad {
    [super viewDidLoad];
    
    self.isInitialVc = YES;
    
    UIImageView *titleView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"AppLogo"]];
    [titleView setContentMode:UIViewContentModeScaleAspectFit];
    self.navigationItem.titleView = titleView;
    [titleView sizeToFit];
    
    self.options = @[
        [LauncherMenuCustomItem vcClass:LauncherNewsViewController.class],
        [LauncherMenuCustomItem vcClass:ContentBrowserViewController.class],
        [LauncherMenuCustomItem vcClass:LauncherProfilesViewController.class],
        [LauncherMenuCustomItem vcClass:LauncherPreferencesViewController.class],
    ].mutableCopy;
    // Minecraft Legends, Dungeons and Dungeons II (CrystallGames.m), after Profiles
    NSUInteger gameRow = 3;
    for (NSDictionary *game in CrystallGames.games) {
        UIViewController *page = [CrystallGames pageForGame:game[@"id"]];
        if (!page) continue;
        LauncherMenuCustomItem *item = [LauncherMenuCustomItem new];
        item.title = game[@"title"];
        // The game's picture once it is loaded (cellForRow), its symbol until then
        item.imageName = [@"crystall-game:" stringByAppendingString:game[@"id"]];
        item.vcArray = @[page];
        [self.options insertObject:item atIndex:gameRow++];
    }
    UIViewController *steam = [CrystallGames steamPage];
    if (steam) {
        LauncherMenuCustomItem *item = [LauncherMenuCustomItem new];
        item.title = @"Steam";
        item.imageName = @"play.tv";
        item.vcArray = @[steam];
        [self.options insertObject:item atIndex:gameRow++];
    }
    if (realUIIdiom != UIUserInterfaceIdiomTV) {
        [self.options addObject:(id)[LauncherMenuCustomItem
                                     title:localize(@"launcher.menu.custom_controls", nil)
                                     imageName:@"gamecontroller" action:^{
            [contentNavigationController performSelector:@selector(enterCustomControls)];
        }]];
    }
    [self.options addObject:
     (id)[LauncherMenuCustomItem
          title:localize(@"launcher.menu.execute_jar", nil)
          imageName:[UIImage systemImageNamed:@"cup.and.saucer"] ? @"cup.and.saucer" : @"shippingbox" action:^{
        [contentNavigationController performSelector:@selector(enterModInstaller)];
    }]];
    
    // TODO: Finish log-uploading service integration
    [self.options addObject:
     (id)[LauncherMenuCustomItem
          title:localize(@"login.menu.sendlogs", nil)
          imageName:@"square.and.arrow.up" action:^{
        NSString *latestlogPath = [NSString stringWithFormat:@"file://%s/latestlog.old.txt", getenv("AME_HOME")];
        NSLog(@"Path is %@", latestlogPath);
        UIActivityViewController *activityVC;
        if (realUIIdiom != UIUserInterfaceIdiomTV) {
            activityVC = [[UIActivityViewController alloc]
                          initWithActivityItems:@[[NSURL URLWithString:latestlogPath]]
                          applicationActivities:nil];
        } else {
            dlopen("/System/Library/PrivateFrameworks/SharingUI.framework/SharingUI", RTLD_GLOBAL);
            activityVC =
            [[NSClassFromString(@"SFAirDropSharingViewControllerTV") alloc]
             performSelector:@selector(initWithSharingItems:)
             withObject:@[[NSURL URLWithString:latestlogPath]]];
        }
        activityVC.popoverPresentationController.sourceView = titleView;
        activityVC.popoverPresentationController.sourceRect = titleView.bounds;
        [self presentViewController:activityVC animated:YES completion:nil];
    }]];
    
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    dateFormatter.dateFormat = @"MM-dd";
    NSString* date = [dateFormatter stringFromDate:NSDate.date];
    if([date isEqualToString:@"06-29"] || [date isEqualToString:@"06-30"] || [date isEqualToString:@"07-01"]) {
        [self.options addObject:(id)[LauncherMenuCustomItem
                                     title:@"Technoblade never dies!"
                                     imageName:@"" action:^{
            openLink(self, [NSURL URLWithString:@"https://youtu.be/DPMluEVUqS0"]);
        }]];
    }
    
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    // iPadOS moves its own focus through a split view's sidebar with a game controller or the arrow
    // keys, and opens every row the focus lands on: pressing down on Home went to Mods & more, and
    // passing "Custom controls" or "Send your logs" opened them. Crystall's controller navigation
    // drives the sidebar itself and opens a row only with A, so keep the system focus out of it.
    self.tableView.selectionFollowsFocus = NO;
    if (@available(iOS 15.0, *)) {
        self.tableView.allowsFocus = NO;
    }

    self.navigationController.toolbarHidden = NO;
    UIActivityIndicatorViewStyle indicatorStyle = UIActivityIndicatorViewStyleMedium;
    UIActivityIndicatorView *toolbarIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:indicatorStyle];
    [toolbarIndicator startAnimating];
    self.toolbarItems = @[
        [[UIBarButtonItem alloc] initWithCustomView:toolbarIndicator],
        [[UIBarButtonItem alloc] init]
    ];
    self.toolbarItems[1].tintColor = UIColor.labelColor;
    
    // Setup the account button
    self.accountBtnItem = [self drawAccountButton];
    
    [self updateAccountInfo];
    
    // Row 0 is Home, which the split view shows first
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:0 inSection:0];
    [self.tableView selectRowAtIndexPath:indexPath animated:YES scrollPosition:UITableViewScrollPositionNone];
    [self tableView:self.tableView didSelectRowAtIndexPath:indexPath];
    self.lastSelectedIndex = 0;
    
    if (getEntitlementValue(@"get-task-allow")) {
        [self displayProgress:localize(@"login.jit.checking", nil)];
        if (isJITEnabled(false)) {
            [self displayProgress:localize(@"login.jit.enabled", nil)];
            [self displayProgress:nil];
        } else if (@available(iOS 17.0, *)) {
            // enabling JIT for 17.0+ is done when we actually launch the game
        } else {
            [self enableJITWithAltKit];
        }
    } else if (!NSProcessInfo.processInfo.macCatalystApp && !getenv("SIMULATOR_DEVICE_NAME")) {
        [self displayProgress:localize(@"login.jit.fail", nil)];
        [self displayProgress:nil];
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:localize(@"login.jit.fail.title", nil)
            message:localize(@"login.jit.fail.description_unsupported", nil)
            preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction* okAction = [UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDefault handler:^(id action){
            exit(-1);
        }];
        [alert addAction:okAction];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self restoreHighlightedSelection];
}

- (UIBarButtonItem *)drawAccountButton {
    if (!self.accountBtnItem) {
        self.accountButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [self.accountButton addTarget:self action:@selector(selectAccount:) forControlEvents:UIControlEventPrimaryActionTriggered];
        self.accountButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;

        self.accountButton.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
        self.accountButton.imageView.contentMode = UIViewContentModeScaleAspectFit;
        self.accountButton.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        self.accountBtnItem = [[UIBarButtonItem alloc] initWithCustomView:self.accountButton];
    }

    [self updateAccountInfo];
    
    return self.accountBtnItem;
}

- (void)restoreHighlightedSelection {
    // Restore the selected row when the view appears again
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:self.lastSelectedIndex inSection:0];
    [self.tableView selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionNone];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return self.options.count;
}

// A system symbol in the middle of 40x40 points. It is asked for in the size it is shown in:
// enlarging the standard one (17 points) made it blurry.
- (UIImage *)menuSymbol:(NSString *)name {
    const CGFloat box = 36, points = 30;
    UIImage *symbol = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points]];
    if (!symbol) return nil;
    CGFloat fit = MIN(box / symbol.size.width, box / symbol.size.height);
    symbol = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points * fit]];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40, 40)];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [symbol drawAtPoint:CGPointMake(20 - symbol.size.width / 2, 20 - symbol.size.height / 2)];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"cell"];
    }

    cell.textLabel.text = [self.options[indexPath.row] title];
    
    NSString *imageName = [self.options[indexPath.row] performSelector:@selector(imageName)];
    cell.imageView.layer.magnificationFilter = kCAFilterLinear;
    cell.imageView.layer.minificationFilter = kCAFilterLinear;
    cell.imageView.image = nil;
    if ([imageName isEqual:@"MenuHome"]) {
        // The crystal, drawn sharp in the colour chosen for the loading screen
        cell.imageView.image = CrystallCrystalIcon(40);
        return cell;
    }
    if ([imageName hasPrefix:@"crystall-game:"]) {
        // Minecraft Legends, Dungeons and Dungeons II: the game's own picture, in its colours
        NSString *gameID = [imageName substringFromIndex:@"crystall-game:".length];
        __weak LauncherMenuViewController *weakSelf = self;
        UIImage *picture = [CrystallGames sidebarPictureForGame:gameID loaded:^{
            [weakSelf.tableView reloadData];
            [weakSelf restoreHighlightedSelection];
        }];
        if (picture) {
            cell.imageView.image = [picture imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
            return cell;
        }
        imageName = [CrystallGames symbolForGame:gameID];
    }
    UIImage *symbol = [self menuSymbol:imageName];
    if (symbol) cell.imageView.image = symbol;
    
    if (cell.imageView.image == nil) {
        cell.imageView.layer.magnificationFilter = kCAFilterNearest;
        cell.imageView.layer.minificationFilter = kCAFilterNearest;
        cell.imageView.image = [UIImage imageNamed:imageName];
        cell.imageView.image = [cell.imageView.image _imageWithSize:CGSizeMake(40, 40)];
    }
    return cell;
}

- (NSInteger)rowShowing:(Class)pageClass {
    for (NSInteger row = 0; row < (NSInteger)self.options.count; row++) {
        if ([self.options[row].vcArray.firstObject isKindOfClass:pageClass]) return row;
    }
    return NSNotFound;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    LauncherMenuCustomItem *selected = self.options[indexPath.row];
    
    if (selected.action != nil) {
        [self restoreHighlightedSelection];
        ((LauncherMenuCustomItem *)selected).action();
    } else {
        if(self.isInitialVc) {
            self.isInitialVc = NO;
        } else {
            self.options[self.lastSelectedIndex].vcArray = contentNavigationController.viewControllers;
            [contentNavigationController setViewControllers:selected.vcArray animated:NO];
            self.lastSelectedIndex = indexPath.row;
        }
        selected.vcArray[0].navigationItem.rightBarButtonItem = self.accountBtnItem;
        selected.vcArray[0].navigationItem.leftBarButtonItem = [LauncherSplitViewController sidebarItemFor:self.splitViewController];
        selected.vcArray[0].navigationItem.leftItemsSupplementBackButton = true;
    }
}

- (void)signInAgain { [self showAccountsFrom:self.accountButton signIn:YES]; }
- (void)selectAccount:(UIButton *)sender { [self showAccountsFrom:sender signIn:NO]; }

- (void)showAccountsFrom:(UIButton *)sender signIn:(BOOL)signIn {
    AccountListViewController *vc = [[AccountListViewController alloc] init];
    vc.signInAtOnce = signIn;
    vc.whenDelete = ^void(NSString* name) {
        if ([name isEqualToString:getPrefObject(@"internal.selected_account")]) {
            BaseAuthenticator.current = nil;
            setPrefObject(@"internal.selected_account", @"");
            [self updateAccountInfo];
        }
    };
    vc.whenItemSelected = ^void() {
        setPrefObject(@"internal.selected_account", BaseAuthenticator.current.authData[@"username"]);
        [self updateAccountInfo];
    };
    if (sender != self.accountButton) {
        // Asked for by Play: go on with it. Play itself is no button that can be pressed since iPadOS 26
        // (a view of the glass bar: pressing it closed the app), so its page does it.
        __weak LauncherMenuViewController *weakSelf = self;
        vc.whenClosed = ^{ [[CrystallShortcuts findLauncherIn:weakSelf.splitViewController] playFromHome]; };
    }
    vc.modalPresentationStyle = UIModalPresentationPopover;
    vc.preferredContentSize = CGSizeMake(350, 250);

    UIPopoverPresentationController *popoverController = vc.popoverPresentationController;
    UIView *from = sender.window ? sender : self.accountButton.window ? self.accountButton : self.view;
    popoverController.sourceView = from;
    popoverController.sourceRect = from.bounds;
    popoverController.permittedArrowDirections = UIPopoverArrowDirectionAny;
    popoverController.delegate = vc;
    [self presentViewController:vc animated:YES completion:nil];
}

// As wide as the picture and the longest name: the bar keeps to a constraint, and the button's own idea of its size
// cuts off the last letter of a long name
- (void)fitAccountButton {
    static char key;
    NSLayoutConstraint *wide = objc_getAssociatedObject(self.accountButton, &key);
    wide.active = NO;
    [self.accountButton sizeToFit];
    if (self.accountButton.currentAttributedTitle.length == 0) return;
    UILabel *words = [UILabel new];
    words.font = self.accountButton.titleLabel.font;
    words.numberOfLines = 0;
    words.attributedText = self.accountButton.currentAttributedTitle;
    CGFloat width = ceil(self.accountButton.currentImage.size.width + [words sizeThatFits:CGSizeMake(1000, 1000)].width) + 14;
    CGRect frame = self.accountButton.frame;
    frame.size.width = width;
    self.accountButton.frame = frame;
    if (!wide) {
        wide = [self.accountButton.widthAnchor constraintEqualToConstant:width];
        wide.priority = 999;
        objc_setAssociatedObject(self.accountButton, &key, wide, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    wide.constant = width;
    wide.active = YES;
}

- (void)updateAccountInfo {
    // The Home page shows the account too
    [NSNotificationCenter.defaultCenter postNotificationName:@"CrystallHomeNeedsRefresh" object:nil];
    NSDictionary *selected = BaseAuthenticator.current.authData;
    CGSize size = CGSizeMake(contentNavigationController.view.frame.size.width, contentNavigationController.view.frame.size.height);
    
    if (selected == nil) {
        if((size.width / 3) > 200) {
            [self.accountButton setAttributedTitle:[[NSAttributedString alloc] initWithString:localize(@"login.option.select", nil)] forState:UIControlStateNormal];
        } else {
            [self.accountButton setAttributedTitle:[NSAttributedString new] forState:UIControlStateNormal];
        }
        [self.accountButton setImage:[UIImage imageNamed:@"DefaultAccount"] forState:UIControlStateNormal];
        [self fitAccountButton];
        if (getenv("DEMO_LOCK")) {
            // The demo account was removed: leave its separate folder as well
            unsetenv("DEMO_LOCK");
            setenv("GAME_DIR", [NSString stringWithFormat:@"%s/Library/Application Support/minecraft", getenv("AME_HOME")].UTF8String, 1);
            [contentNavigationController fetchLocalVersionList];
            [contentNavigationController performSelector:@selector(reloadProfileList)];
        }
        return;
    }

    // Remove the prefix "Demo." if there is
    BOOL isDemo = [selected[@"username"] hasPrefix:@"Demo."];
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:[selected[@"username"] substringFromIndex:(isDemo?5:0)]];

    // Check if we're switching between demo and full mode
    BOOL shouldUpdateProfiles = (getenv("DEMO_LOCK")!=NULL) != isDemo;

    // Reset states
    unsetenv("DEMO_LOCK");
    setenv("GAME_DIR", [NSString stringWithFormat:@"%s/Library/Application Support/minecraft", getenv("AME_HOME")].UTF8String, 1);

    id subtitle;
    if (isDemo) {
        subtitle = localize(@"login.option.demo", nil);
        setenv("DEMO_LOCK", "1", 1);
        setenv("GAME_DIR", [NSString stringWithFormat:@"%s/.demo", getenv("AME_HOME")].UTF8String, 1);
    } else if (selected[@"xboxGamertag"] == nil) {
        subtitle = localize(@"login.option.local", nil);
    } else if ([selected[@"xboxGamertag"] caseInsensitiveCompare:title.string] == NSOrderedSame) {
        // Gamertag is the same as the Minecraft name; don't show the name twice
        subtitle = localize(@"login.option.microsoft", nil);
    } else {
        // Display the Xbox gamertag for online accounts
        subtitle = selected[@"xboxGamertag"];
    }

    subtitle = [[NSAttributedString alloc] initWithString:subtitle attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12]}];
    [title appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:nil]];
    [title appendAttributedString:subtitle];
    
    if((size.width / 3) > 200) {
        [self.accountButton setAttributedTitle:title forState:UIControlStateNormal];
    } else {
        [self.accountButton setAttributedTitle:[NSAttributedString new] forState:UIControlStateNormal];
    }
    
    UIImage *placeholder = [UIImage imageNamed:@"DefaultAccount"];
    [self.accountButton setImage:placeholder forState:UIControlStateNormal];
    NSString *accountName = selected[@"username"];
    __weak LauncherMenuViewController *weakSelf = self;
    loadAccountAvatar(selected, placeholder.size.width, ^(UIImage *image) {
        // Skip a skin that arrives after the user switched to another account
        if (!image || ![BaseAuthenticator.current.authData[@"username"] isEqual:accountName]) return;
        [weakSelf.accountButton setImage:image forState:UIControlStateNormal];
        [weakSelf fitAccountButton];
    });
    [self fitAccountButton];

    // Update profiles and local version list if needed
    if (shouldUpdateProfiles) {
        [contentNavigationController fetchLocalVersionList];
        [contentNavigationController performSelector:@selector(reloadProfileList)];
    }

    // Update tableView whenever we have
    UITableViewController *tableVC = contentNavigationController.viewControllers.lastObject;
    if ([tableVC isKindOfClass:UITableViewController.class]) {
        [tableVC.tableView reloadData];
    }
}

- (void)displayProgress:(NSString *)status {
    if (status == nil) {
        [(UIActivityIndicatorView *)self.toolbarItems[0].customView stopAnimating];
    } else {
        self.toolbarItems[1].title = status;
    }
}

- (void)enableJITWithAltKit {
    [ALTServerManager.sharedManager startDiscovering];
    [ALTServerManager.sharedManager autoconnectWithCompletionHandler:^(ALTServerConnection *connection, NSError *error) {
        if (error) {
            NSLog(@"[AltKit] Could not auto-connect to server. %@", error.localizedRecoverySuggestion);
            [self displayProgress:localize(@"login.jit.fail", nil)];
            [self displayProgress:nil];
        }
        [connection enableUnsignedCodeExecutionWithCompletionHandler:^(BOOL success, NSError *error) {
            if (success) {
                NSLog(@"[AltKit] Successfully enabled JIT compilation!");
                [ALTServerManager.sharedManager stopDiscovering];
                [self displayProgress:localize(@"login.jit.enabled", nil)];
                [self displayProgress:nil];
            } else {
                NSLog(@"[AltKit] Error enabling JIT: %@", error.localizedRecoverySuggestion);
                [self displayProgress:localize(@"login.jit.fail", nil)];
                [self displayProgress:nil];
            }
            [connection disconnect];
        }];
    }];
}

@end
