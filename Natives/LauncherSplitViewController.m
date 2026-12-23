#import "LauncherSplitViewController.h"
#import "CrystallControllerNav.h"
#import "CrystallDeviceExtras.h"
#import "CrystallBackdrop.h"
#import "CrystallUpdateCheck.h"
#import "LauncherMenuViewController.h"
#import "LauncherProfilesViewController.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "UIKit+hook.h"
#import "utils.h"

extern NSMutableDictionary *prefDict;

@interface LauncherSplitViewController ()<UISplitViewControllerDelegate>{
}
@end

@implementation LauncherSplitViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    if ([getPrefObject(@"control.control_safe_area") length] == 0) {
        setPrefObject(@"control.control_safe_area", NSStringFromUIEdgeInsets(getDefaultSafeArea()));
    }

    self.delegate = self;
    // Game controllers can drive the launcher
    [CrystallControllerNav start];

    UINavigationController *masterVc = [[UINavigationController alloc] initWithRootViewController:[[LauncherMenuViewController alloc] init]];
    // Start on the Home page
    LauncherNavigationController *detailVc = [[LauncherNavigationController alloc] initWithRootViewController:[[LauncherNewsViewController alloc] init]];
    detailVc.toolbarHidden = NO;

    self.viewControllers = @[masterVc, detailVc];
    [self changeDisplayModeForSize:self.view.frame.size];
    
    self.maximumPrimaryColumnWidth = self.view.bounds.size.width * 0.95;
}

#pragma mark - Keyboard shortcuts and dropped files

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [CrystallDeviceExtras installDropTargetOn:self];
    // The Home background behind every screen of the launcher
    [CrystallBackdrop installIn:self];
    [self becomeFirstResponder];
    // A newer beta in Crystall's SideStore source: say so (once per launch)
    [CrystallUpdateCheck checkAtLaunchFrom:self];
}

- (UIKeyCommand *)crystallCommand:(NSString *)title input:(NSString *)input flags:(UIKeyModifierFlags)flags action:(SEL)action value:(id)value {
    UIKeyCommand *command = [UIKeyCommand commandWithTitle:title image:nil action:action input:input modifierFlags:flags propertyList:value];
    if (@available(iOS 15.0, *)) command.wantsPriorityOverSystemBehavior = YES;
    return command;
}

// Hold ⌘ on a hardware keyboard to see these
- (NSArray<UIKeyCommand *> *)keyCommands {
    NSMutableArray *commands = [NSMutableArray arrayWithObject:
        [self crystallCommand:localize(@"Play", nil) input:@"\r" flags:UIKeyModifierCommand action:@selector(crystallPlay:) value:nil]];
    UINavigationController *sidebar = self.viewControllers.firstObject;
    LauncherMenuViewController *menu = [sidebar isKindOfClass:UINavigationController.class] ? (id)sidebar.viewControllers.firstObject : nil;
    if ([menu isKindOfClass:LauncherMenuViewController.class]) {
        NSArray *options = [menu valueForKey:@"options"];
        for (NSUInteger i = 0; i < MIN(options.count, 9); i++) {
            NSString *title = [(LauncherMenuCustomItem *)options[i] title];
            if (title.length == 0) continue;
            [commands addObject:[self crystallCommand:title input:[NSString stringWithFormat:@"%lu", (unsigned long)i + 1]
                flags:UIKeyModifierCommand action:@selector(crystallSidebar:) value:@(i)]];
        }
        // Settings comes after the Minecraft games
        NSInteger settingsRow = [menu rowShowing:NSClassFromString(@"LauncherPreferencesViewController")];
        if (settingsRow != NSNotFound) {
            [commands addObject:[self crystallCommand:localize(@"crystall.keys.settings", nil) input:@"," flags:UIKeyModifierCommand
                action:@selector(crystallSidebar:) value:@(settingsRow)]];
        }
    }
    [commands addObject:[self crystallCommand:localize(@"crystall.keys.sidebar", nil) input:@"s" flags:UIKeyModifierCommand | UIKeyModifierControl
        action:@selector(crystallToggleSidebar:) value:nil]];
    return commands;
}

- (void)crystallPlay:(UIKeyCommand *)command {
    LauncherNavigationController *nav = self.viewControllers.lastObject;
    if ([nav isKindOfClass:LauncherNavigationController.class] && !self.presentedViewController) [nav playFromHome];
}

- (void)crystallSidebar:(UIKeyCommand *)command {
    UINavigationController *sidebar = self.viewControllers.firstObject;
    LauncherMenuViewController *menu = [sidebar isKindOfClass:UINavigationController.class] ? (id)sidebar.viewControllers.firstObject : nil;
    NSInteger row = [command.propertyList integerValue];
    if (![menu isKindOfClass:LauncherMenuViewController.class] || self.presentedViewController ||
        row >= [menu tableView:menu.tableView numberOfRowsInSection:0]) return;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:row inSection:0];
    [menu.tableView selectRowAtIndexPath:indexPath animated:YES scrollPosition:UITableViewScrollPositionNone];
    [menu tableView:menu.tableView didSelectRowAtIndexPath:indexPath];
}

- (void)crystallToggleSidebar:(UIKeyCommand *)command {
    [UIView animateWithDuration:0.3 animations:^{
        self.preferredDisplayMode = self.displayMode == UISplitViewControllerDisplayModeSecondaryOnly
            ? UISplitViewControllerDisplayModeOneBesideSecondary : UISplitViewControllerDisplayModeSecondaryOnly;
    }];
}

+ (UIBarButtonItem *)sidebarItemFor:(UISplitViewController *)split {
    // An iPhone on iOS 26 puts it into the bar itself; a second one is an empty circle
    if (_UISolariumEnabled && _UISolariumEnabled() && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) return nil;
    return split.displayModeButtonItem;
}

// On iOS 26 the sidebar has its own toggle, and the split view's display mode button
// shows up as an empty circle while the sidebar is beside the content: hide it then.
- (void)updateDisplayModeButtonForMode:(UISplitViewControllerDisplayMode)displayMode {
    BOOL hasLiquidGlass = _UISolariumEnabled && _UISolariumEnabled();
    if (!hasLiquidGlass) return;
    if (@available(iOS 16.0, *)) {
        self.displayModeButtonItem.hidden = (displayMode == UISplitViewControllerDisplayModeOneBesideSecondary);
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateDisplayModeButtonForMode:self.displayMode];
}

- (void)splitViewController:(UISplitViewController *)svc willChangeToDisplayMode:(UISplitViewControllerDisplayMode)displayMode {
    [self updateDisplayModeButtonForMode:displayMode];
    if (self.preferredDisplayMode != displayMode && self.displayMode != UISplitViewControllerDisplayModeSecondaryOnly) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;
        });
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [self changeDisplayModeForSize:size];
}

- (void)changeDisplayModeForSize:(CGSize)size {
    BOOL isPortrait = size.height > size.width;
    if (self.preferredDisplayMode == 0 || self.displayMode != UISplitViewControllerDisplayModeSecondaryOnly) {
        if(!getPrefBool(@"general.hidden_sidebar")) {
            self.preferredDisplayMode = isPortrait ?
                UISplitViewControllerDisplayModeOneOverSecondary :
                UISplitViewControllerDisplayModeOneBesideSecondary;
        } else {
            self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;
        }
    }
    self.preferredSplitBehavior = isPortrait ?
        UISplitViewControllerSplitBehaviorOverlay :
        UISplitViewControllerSplitBehaviorTile;
}

- (void)dismissViewController {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
