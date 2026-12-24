#import "CrystallPCPage.h"
#import "CrystallPC.h"
#import "LauncherPreferences.h"
#import "utils.h"

typedef NS_ENUM(NSInteger, Part) { PartSwitch, PartAddress, PartPaired, PartDay, Parts };

@implementation CrystallPCPage {
    NSArray<NSDictionary *> *_pcs;
    NSTimer *_timer;
}

+ (void)openFrom:(UIViewController *)presenter {
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:[[self alloc] initWithStyle:UITableViewStyleInsetGrouped]];
    screen.modalPresentationStyle = UIModalPresentationFormSheet;
    [presenter presentViewController:screen animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = localize(@"crystall.pc.page", nil);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    _pcs = [CrystallPC pcs];
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

// A PC that pairs, or another network, shows while the page is open
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    __weak CrystallPCPage *weakSelf = self;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { [weakSelf look]; }];
    [self look];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

- (void)look {
    NSArray *pcs = [CrystallPC pcs];
    if (![pcs isEqualToArray:_pcs]) {
        _pcs = pcs;
        [self.tableView reloadData];
        return;
    }
    UITableViewCell *address = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:PartAddress]];
    address.detailTextLabel.text = [CrystallPC address] ?: localize(@"crystall.pc.no_address", nil);
    [address setNeedsLayout];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return Parts; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == PartPaired ? MAX((NSInteger) _pcs.count, 1) : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return section == PartPaired ? localize(@"preference.title.pc_list", nil) : nil; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == PartPaired) return _pcs.count ? localize(@"crystall.pc.list", nil) : nil;
    return localize(section == PartSwitch ? @"preference.detail.pc_link" : section == PartAddress ? @"preference.detail.pc_address" : @"preference.detail.pc_day", nil);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:at.section == PartAddress ? UITableViewCellStyleValue1 : UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (at.section == PartSwitch || at.section == PartDay) {
        BOOL link = at.section == PartSwitch;
        cell.textLabel.text = localize(link ? @"preference.title.pc_link" : @"preference.title.pc_day", nil);
        cell.imageView.image = [UIImage systemImageNamed:link ? @"desktopcomputer" : @"clock"];
        UISwitch *view = [UISwitch new];
        view.on = getPrefBool(link ? @"general.pc_link" : @"general.pc_day");
        view.accessibilityLabel = cell.textLabel.text;
        [view addTarget:self action:link ? @selector(link:) : @selector(day:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = view;
    } else if (at.section == PartAddress) {
        cell.textLabel.text = localize(@"preference.title.pc_address", nil);
        cell.detailTextLabel.text = [CrystallPC address] ?: localize(@"crystall.pc.no_address", nil);
        cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
        cell.imageView.image = [UIImage systemImageNamed:@"network"];
    } else if (!_pcs.count) {
        cell.textLabel.text = localize(@"crystall.pc.list.none", nil);
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
    } else {
        NSDictionary *pc = _pcs[at.row];
        BOOL blocked = [pc[@"blocked"] boolValue];
        cell.textLabel.text = blocked ? [NSString stringWithFormat:localize(@"crystall.pc.blocked", nil), pc[@"name"]] : pc[@"name"];
        cell.imageView.image = [UIImage systemImageNamed:blocked ? @"nosign" : @"desktopcomputer"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

- (void)link:(UISwitch *)view {
    setPrefBool(@"general.pc_link", view.on);
    [CrystallPC update];
    [self look];
}

- (void)day:(UISwitch *)view {
    setPrefBool(@"general.pc_day", view.on);
    [CrystallPC dayChanged:view.on];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    // A game controller presses the row, not the switch
    UISwitch *view = (id)[table cellForRowAtIndexPath:at].accessoryView;
    if ([view isKindOfClass:UISwitch.class]) {
        [view setOn:!view.on animated:YES];
        [view sendActionsForControlEvents:UIControlEventValueChanged];
        return;
    }
    if (at.section != PartPaired || at.row >= (NSInteger) _pcs.count) return;
    NSDictionary *pc = _pcs[at.row];
    NSNumber *seen = pc[@"seen"];
    NSString *when = seen.longLongValue ? [NSString stringWithFormat:localize(@"crystall.pc.seen", nil), [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:seen.doubleValue]
        dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]] : nil;
    UIAlertController *one = [UIAlertController alertControllerWithTitle:pc[@"name"] message:when preferredStyle:UIAlertControllerStyleAlert];
    void (^add)(NSString *, UIAlertActionStyle, void (^)(void)) = ^(NSString *key, UIAlertActionStyle style, void (^then)(void)) {
        [one addAction:[UIAlertAction actionWithTitle:localize(key, nil) style:style handler:^(UIAlertAction *action) {
            then();
            [self look];
        }]];
    };
    if ([pc[@"blocked"] boolValue]) {
        add(@"crystall.pc.unblock", UIAlertActionStyleDefault, ^{ [CrystallPC unblock:pc[@"id"]]; });
    } else {
        add(@"crystall.pc.remove", UIAlertActionStyleDestructive, ^{ [CrystallPC forget:pc[@"id"] block:NO]; });
        add(@"crystall.pc.block", UIAlertActionStyleDestructive, ^{ [CrystallPC forget:pc[@"id"] block:YES]; });
    }
    [one addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:one animated:YES completion:nil];
}

@end
