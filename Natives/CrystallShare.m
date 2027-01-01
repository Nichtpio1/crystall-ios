#import "CrystallShare.h"
#import "CrystallPC.h"
#import "UIKit+hook.h"
#import "utils.h"

static NSString *Say(NSString *key) { return localize([@"crystall.share." stringByAppendingString:key], nil); }

#pragma mark - The eye above the game

@interface CrystallShareWindow : UIWindow
@end
@implementation CrystallShareWindow
// Everything beside the eye belongs to the game
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self || (hit == self.rootViewController.view && !self.rootViewController.presentedViewController) ? nil : hit;
}
@end

@interface CrystallShareEye : UIViewController
@end
@implementation CrystallShareEye
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

static CrystallShareWindow *above;
static UIButton *eye;
static NSTimer *watching;
static NSDictionary<NSString *, NSString *> *there; // who watched when it was looked last: id, name
static __weak UIWindow *keyBefore;

@interface CrystallShare () <UIAdaptivePresentationControllerDelegate>
@end

@implementation CrystallShare {
    NSArray<NSDictionary *> *_viewers;
    NSString *_code;
    NSTimer *_timer;
    BOOL _busy, _everywhere;
}

+ (UINavigationController *)page {
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:[[self alloc] initWithStyle:UITableViewStyleInsetGrouped]];
    screen.modalPresentationStyle = UIModalPresentationFormSheet;
    return screen;
}

+ (void)openFrom:(UIViewController *)presenter { [presenter presentViewController:[self page] animated:YES completion:nil]; }

// From the start of sharing to its end
+ (void)watch {
    if (watching || ![CrystallPC inviteCode]) return;
    there = @{};
    watching = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [self look]; }];
    [self look];
}

+ (void)look {
    if (![CrystallPC inviteCode]) {
        [watching invalidate];
        watching = nil;
        if (!above.rootViewController.presentedViewController) [self hide];
        return;
    }
    if ([CrystallPC gameRuns]) [self show];
    else if (!above.rootViewController.presentedViewController) [self hide];
    NSMutableDictionary *now = [NSMutableDictionary new];
    for (NSDictionary *one in [CrystallPC viewers]) if (one[@"since"]) now[one[@"id"]] = one[@"name"];
    NSString *news = nil;
    for (NSString *one in now) if (!there[one]) news = [NSString stringWithFormat:Say(@"came"), now[one]];
    for (NSString *one in there) if (!now[one] && !news) news = [NSString stringWithFormat:Say(@"left"), there[one]];
    if (now.count != there.count || news) {
        there = now;
        [self title:news];
        if (news) {
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, news);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self title:nil]; });
        }
    }
}

+ (void)title:(NSString *)news {
    UIButtonConfiguration *look = eye.configuration;
    if (!look) return;
    look.title = news ?: [NSString stringWithFormat:@"%lu", (unsigned long) there.count];
    eye.configuration = look;
    eye.accessibilityLabel = [NSString stringWithFormat:Say(@"eye"), (unsigned long) there.count];
}

+ (void)hide {
    above.hidden = YES;
    above = nil;
    eye = nil;
}

+ (void)show {
    UIWindowScene *scene = UIWindow.mainWindow.windowScene;
    if (above || !scene) return;
    above = [[CrystallShareWindow alloc] initWithWindowScene:scene];
    above.windowLevel = UIWindowLevelAlert - 2; // under the black screen of a PC
    above.backgroundColor = UIColor.clearColor;
    above.tintColor = UIWindow.mainWindow.tintColor;
    CrystallShareEye *screen = [CrystallShareEye new];
    screen.view.backgroundColor = UIColor.clearColor;
    UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
    look.image = [UIImage systemImageNamed:@"eye" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium]];
    look.imagePadding = 6;
    look.baseBackgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    look.baseForegroundColor = UIColor.whiteColor;
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.buttonSize = UIButtonConfigurationSizeSmall;
    eye = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        UIViewController *root = above.rootViewController;
        if (!root || root.presentedViewController) return;
        keyBefore = nil;
        for (UIWindow *one in above.windowScene.windows) if (one.isKeyWindow && one != above) keyBefore = one;
        UINavigationController *page = [self page];
        page.presentationController.delegate = page.viewControllers.firstObject;
        [root presentViewController:page animated:YES completion:nil];
    }]];
    eye.translatesAutoresizingMaskIntoConstraints = NO;
    [screen.view addSubview:eye];
    [NSLayoutConstraint activateConstraints:@[
        [eye.centerXAnchor constraintEqualToAnchor:screen.view.centerXAnchor], [eye.topAnchor constraintEqualToAnchor:screen.view.safeAreaLayoutGuide.topAnchor constant:6],
        [eye.widthAnchor constraintLessThanOrEqualToAnchor:screen.view.widthAnchor multiplier:0.7],
    ]];
    above.rootViewController = screen;
    above.hidden = NO; // never the key window by itself: the game keeps the keyboard
    [self title:nil];
}

#pragma mark - The page

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = localize(@"crystall.share", nil);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    [self look];
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    __weak CrystallShare *weakSelf = self;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weakSelf look]; }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(look) name:[CrystallPC viewersChanged] object:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self name:[CrystallPC viewersChanged] object:nil];
    [keyBefore makeKeyWindow]; // the game has the keyboard again
    keyBefore = nil;
}

- (void)look {
    NSArray *viewers = [CrystallPC viewers];
    NSString *code = [CrystallPC inviteCode];
    BOOL everywhere = [CrystallPC everywhere];
    if (_viewers && [viewers isEqualToArray:_viewers] && (code == _code || [code isEqualToString:_code]) && everywhere == _everywhere) return;
    _everywhere = everywhere;
    _viewers = viewers;
    _code = code;
    [self.tableView reloadData];
}

// Nobody is invited: one button. Then the code, what to do with it, and who is there
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _code ? 3 : 1 + (_viewers.count > 0); }
- (NSInteger)part:(NSInteger)section { return _code ? section : section ? 2 : 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    NSInteger part = [self part:section];
    return part == 1 ? 3 : part == 2 ? MAX((NSInteger) _viewers.count, 1) : 1;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    NSInteger part = [self part:section];
    return part == 0 ? Say(@"code") : part == 2 ? Say(@"who") : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    NSInteger part = [self part:section];
    return part == 3 ? Say(@"how") : part == 0 ? [NSString stringWithFormat:@"%@\n\n%@", Say(_everywhere ? @"far.on" : @"far.off"), Say(@"code.how")] : part == 2 && _viewers.count ? Say(@"who.how") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    NSInteger part = [self part:at.section];
    if (part == 0) {
        cell.textLabel.text = _code;
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.numberOfLines = 1;
        cell.textLabel.adjustsFontSizeToFitWidth = YES;
        cell.textLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleLargeTitle] scaledFontForFont:[UIFont monospacedSystemFontOfSize:34 weight:UIFontWeightSemibold]];
        cell.textLabel.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        // One letter after the other
        cell.accessibilityAttributedLabel = [[NSAttributedString alloc] initWithString:_code attributes:@{UIAccessibilitySpeechAttributeSpellOut: @YES}];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (part == 1 || part == 3) {
        NSInteger what = part == 3 ? 3 : at.row;
        cell.textLabel.text = Say(@[@"send", @"new", @"stop", @"start"][what]);
        cell.imageView.image = [UIImage systemImageNamed:@[@"square.and.arrow.up", @"arrow.clockwise", @"xmark.circle", @"eye"][what]];
        cell.textLabel.textColor = what == 2 ? UIColor.systemRedColor : UIColor.labelColor;
        cell.imageView.tintColor = what == 2 ? UIColor.systemRedColor : nil;
        cell.accessibilityTraits = UIAccessibilityTraitButton;
        return cell;
    }
    if (!_viewers.count) {
        cell.textLabel.text = Say(@"nobody");
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSDictionary *one = _viewers[at.row];
    BOOL guest = [one[@"guest"] boolValue];
    cell.textLabel.text = one[@"name"];
    cell.detailTextLabel.text = !one[@"since"] ? Say(@"waits") : [NSString stringWithFormat:Say(guest ? @"since" : @"since.own"),
        [NSDateFormatter localizedStringFromDate:one[@"since"] dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle]];
    cell.imageView.image = [UIImage systemImageNamed:guest ? @"person" : @"desktopcomputer"];
    UIButtonConfiguration *look = [UIButtonConfiguration tintedButtonConfiguration];
    look.title = Say(@"kick");
    look.baseForegroundColor = look.baseBackgroundColor = UIColor.systemRedColor;
    look.buttonSize = UIButtonConfigurationSizeSmall;
    __weak CrystallShare *weakSelf = self;
    UIButton *kick = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf kick:one]; }]];
    kick.accessibilityLabel = [NSString stringWithFormat:Say(@"kick.who"), one[@"name"]];
    [kick sizeToFit];
    cell.accessoryView = kick;
    return cell;
}

- (void)kick:(NSDictionary *)one {
    __weak CrystallShare *weakSelf = self;
    [CrystallPC kick:one[@"id"] done:^{ [weakSelf look]; }];
}

- (void)make {
    if (_busy) return;
    _busy = YES;
    __weak CrystallShare *weakSelf = self;
    [CrystallPC invite:^(BOOL good) {
        CrystallShare *me = weakSelf;
        if (!good) [CrystallPC endInvite];
        [CrystallShare watch];
        if (!me) return;
        me->_busy = NO;
        [me look];
        if (good) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.watch.failed", nil) message:localize(@"crystall.pc.no_address", nil) preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
        [me presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    NSInteger part = [self part:at.section];
    if (part == 2 && at.row < (NSInteger) _viewers.count) { // a game controller presses the row, not the button
        NSDictionary *one = _viewers[at.row];
        UIAlertController *ask = [UIAlertController alertControllerWithTitle:one[@"name"] message:Say(@"who.how") preferredStyle:UIAlertControllerStyleAlert];
        [ask addAction:[UIAlertAction actionWithTitle:Say(@"kick") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { [self kick:one]; }]];
        [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ask animated:YES completion:nil];
    } else if (part == 3 || (part == 1 && at.row == 1)) {
        [self make];
    } else if (part == 1 && at.row == 2) {
        [CrystallPC endInvite];
        [self look];
    } else if (part == 1) {
        NSString *text = [NSString stringWithFormat:Say(@"text"), _code];
        UIActivityViewController *send = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
        UITableViewCell *cell = [table cellForRowAtIndexPath:at];
        send.popoverPresentationController.sourceView = cell;
        send.popoverPresentationController.sourceRect = cell.bounds;
        [self presentViewController:send animated:YES completion:nil];
    }
}

@end
