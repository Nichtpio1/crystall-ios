#import "CrystallWatch.h"
#import <arpa/inet.h>
#import "CrystallGames.h"
#import "CrystallPC.h"
#import "pclink/far.h"
#import "pclink/link_client.h"
#import "utils.h"

static NSString *Say(NSString *key) { return localize([@"crystall.watch." stringByAppendingString:key], nil); }
static NSString *Text(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static BOOL Yes(id value) { return [value isKindOfClass:NSNumber.class] && [value boolValue]; }
static void OnMain(dispatch_block_t block) { dispatch_async(dispatch_get_main_queue(), block); }
static void InBackground(dispatch_block_t block) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), block); }

static NSString *Account(NSData *identity) {
    NSMutableString *text = [@"to-" mutableCopy];
    for (NSUInteger i = 0; i < identity.length; i++) [text appendFormat:@"%02x", ((const uint8_t *) identity.bytes)[i]];
    return text;
}

static void Tell(UIViewController *screen, NSString *text) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:Say(@"failed") message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    [screen presentViewController:alert animated:YES completion:nil];
}

// A device in the network that has Crystall open
@interface CrystallWatchPlace : NSObject
@property(nonatomic) NSString *name, *address;
@property(nonatomic) uint16_t port;
@property(nonatomic) BOOL shares; // somebody there lets others watch
// As a guest: the code that was typed, and the key this visit was given for coming back. Only in memory
@property(atomic) NSString *code, *guestName;
@property(atomic) NSString *room; // through the relay, not in this network (far.h)
@property(atomic) NSData *ticket;
@property(atomic) BOOL over; // not let in any more: no use in knocking again and again
@end
@implementation CrystallWatchPlace

- (CrystallLinkPeer *)visit:(CrystallLinkProblem *)problem why:(NSString **)why {
    CrystallLinkProblem ignored;
    if (!problem) problem = &ignored;
    NSString *code = self.code;
    if (self.over) {
        *problem = CrystallLinkNoInvite;
        return nil;
    }
    for (int back = self.ticket != nil; back >= 0; back--) {
        NSData *ticket = back ? self.ticket : nil;
        NSData *(^key)(NSData *) = ^(NSData *identity) { return back ? ticket : [CrystallLinkInvite keyOf:code host:identity]; };
        CrystallFarProblem far;
        CrystallLinkPeer *peer = self.room
            ? [CrystallLinkPeer over:[CrystallFar visit:self.room server:CrystallFar.server problem:&far] identity:[CrystallPC identity] mode:back ? 3 : 2 key:key problem:problem]
            : [CrystallLinkPeer visit:self.address port:self.port identity:[CrystallPC identity] back:back key:key problem:problem];
        if (!peer) {
            if (*problem == CrystallLinkNoInvite) continue;
            return nil;
        }
        if ([peer ask:@{@"do": @"hello", @"name": self.guestName ?: UIDevice.currentDevice.name} problem:why]) {
            if (!back) self.ticket = peer.pairKey;
            return peer;
        }
        // It hung up without a word: another code than this one
        *problem = CrystallLinkNoInvite;
        [peer close];
        if (why && *why) return nil;
    }
    self.over = YES;
    return nil;
}

// Waits. nil: see `problem`, or `why` in the device's own words
- (CrystallLinkPeer *)open:(CrystallLinkProblem *)problem why:(NSString **)why {
    if (self.code) return [self visit:problem why:why];
    CrystallLinkPeer *peer = [CrystallLinkPeer connectTo:self.address port:self.port identity:[CrystallPC identity]
        key:^(NSData *identity) { return [CrystallPC secret:Account(identity)]; } problem:problem];
    if (peer && [peer ask:@{@"do": @"hello", @"name": UIDevice.currentDevice.name} problem:why]) return peer;
    // Its key and ours do not fit any more: it hangs up at the first message
    if (peer && problem) *problem = CrystallLinkNotPaired;
    [peer close];
    return nil;
}

@end

#pragma mark - A list to choose from

@interface CrystallWatchPick : UITableViewController
// {name, more}
@property(nonatomic) NSArray<NSDictionary *> *rows;
@property(nonatomic) NSString *note, *none;
@property(nonatomic, copy) void (^chosen)(CrystallWatchPick *page, NSInteger row);
@end

@implementation CrystallWatchPick

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return self.rows.count ? self.note : self.none; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.textLabel.text = Text(self.rows[at.row][@"name"]);
    cell.detailTextLabel.text = Text(self.rows[at.row][@"more"]);
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    self.chosen(self, at.row);
}

@end

#pragma mark - One device: what runs there and what can be started

@interface CrystallWatchDevice : UITableViewController
@property(nonatomic) CrystallWatchPlace *place;
@property(nonatomic) BOOL onlyWorlds;
@end

@implementation CrystallWatchDevice {
    dispatch_queue_t _talk;
    CrystallLinkPeer *_peer; // only on _talk
    NSDictionary *_state;
    NSArray<NSDictionary *> *_games, *_versions;
    NSTimer *_timer;
    BOOL _asks, _wants, _shows;
    int _lost;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.place.name;
    _wants = self.place.code != nil; // a guest is here for one thing
    _talk = dispatch_queue_create("crystall.watch", DISPATCH_QUEUE_SERIAL);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _shows = NO;
    __weak CrystallWatchDevice *weakSelf = self;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { [weakSelf look]; }];
    [self look];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
    dispatch_async(_talk, ^{
        [self->_peer close];
        self->_peer = nil;
    });
}

// Asks on the kept connection, once more with a new one if that is over
- (id)ask:(NSDictionary *)what why:(NSString **)why {
    for (int i = 0; i < 2; i++) {
        BOOL fresh = !_peer;
        if (!_peer) _peer = [self.place open:NULL why:why];
        id answer = [_peer ask:what problem:why];
        if (answer || (why && *why)) return answer;
        [_peer close];
        _peer = nil;
        if (fresh) break;
    }
    return nil;
}

- (void)look {
    if (_asks || _shows) return;
    _asks = YES;
    BOOL all = !_versions && !self.place.code;
    dispatch_async(_talk, ^{
        NSString *why = nil;
        NSDictionary *state = [self ask:@{@"do": @"state"} why:&why], *library = state && all ? [self ask:@{@"do": @"library"} why:&why] : nil;
        OnMain(^{
            self->_asks = NO;
            if (!self->_timer) return;
            [self got:[state isKindOfClass:NSDictionary.class] ? state : nil library:[library isKindOfClass:NSDictionary.class] ? library : nil];
        });
    });
}

static NSArray *Rows(id list) {
    NSMutableArray *rows = [NSMutableArray new];
    if ([list isKindOfClass:NSArray.class]) for (id one in list) if ([one isKindOfClass:NSDictionary.class]) [rows addObject:one];
    return rows;
}

- (void)got:(NSDictionary *)state library:(NSDictionary *)library {
    _lost = state ? 0 : _lost + 1;
    if (library) {
        _games = Rows(library[@"games"]);
        _versions = Rows(library[@"instances"]);
    }
    if (!state && _lost < 3) return;
    BOOL changed = library || ![Text(state[@"game"]) isEqualToString:Text(_state[@"game"])] || Yes(state[@"streamable"]) != Yes(_state[@"streamable"]) || !state != !_state || !_state;
    _state = state;
    if (changed) [self.tableView reloadData];
    if (_wants && Yes(state[@"streamable"])) [self play];
}

- (void)play {
    _wants = NO;
    _shows = YES;
    CrystallWatchPlace *place = self.place;
    CrystallLinkWire *wire = [[CrystallLinkWire alloc] initWithJava:Yes(_state[@"java"]) guest:place.code != nil connect:^(NSString **why) { return [place open:NULL why:why]; }];
    [CrystallGames showWire:wire name:place.name from:self];
}

- (void)start:(NSDictionary *)what {
    dispatch_async(_talk, ^{
        NSString *why = nil;
        id answer = [self ask:what why:&why];
        OnMain(^{
            self->_wants = answer != nil;
            if (!answer) Tell(self, why ?: Say(@"gone"));
            else [self.tableView reloadData];
        });
    });
}

#pragma mark Worlds

- (void)pick:(NSString *)title rows:(NSArray<NSDictionary *> *)rows note:(NSString *)note none:(NSString *)none then:(void (^)(CrystallWatchPick *page, NSInteger row))then {
    CrystallWatchPick *page = [[CrystallWatchPick alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = title;
    page.rows = rows;
    page.note = note;
    page.none = none;
    page.chosen = then;
    [self.navigationController pushViewController:page animated:YES];
}

static NSString *Bytes(id size) { return [NSByteCountFormatter stringFromByteCount:[size isKindOfClass:NSNumber.class] ? [size longLongValue] : 0 countStyle:NSByteCountFormatterCountStyleFile]; }

static unsigned long long SizeOf(NSString *folder) {
    unsigned long long size = 0;
    NSDirectoryEnumerator *all = [NSFileManager.defaultManager enumeratorAtPath:folder];
    for (NSString *path in all) if ([all.fileAttributes.fileType isEqual:NSFileTypeRegular] && ![path.lastPathComponent isEqualToString:@"session.lock"]) size += all.fileAttributes.fileSize;
    return size;
}

// {name, more: the version, path or key}
static NSArray<NSDictionary *> *Places(NSArray<NSDictionary *> *versions) {
    NSMutableArray *rows = [NSMutableArray new];
    for (NSDictionary *one in versions) {
        NSMutableDictionary *row = [one mutableCopy];
        row[@"name"] = Text(one[@"name"]);
        row[@"more"] = Text(one[@"version"]);
        [rows addObject:row];
    }
    return rows;
}

- (void)getWorld {
    CrystallWatchPlace *place = self.place;
    NSArray *there = Places([_versions filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *one, NSDictionary *b) {
        return [one[@"worlds"] isKindOfClass:NSNumber.class] && [one[@"worlds"] intValue] > 0;
    }]]);
    __weak CrystallWatchDevice *weakSelf = self;
    [self pick:Say(@"worlds.get") rows:there note:Say(@"worlds.version") none:Say(@"worlds.none") then:^(CrystallWatchPick *page, NSInteger row) {
        NSString *version = Text(there[row][@"key"]);
        InBackground(^{
            NSString *why = nil;
            CrystallLinkPeer *peer = [place open:NULL why:&why];
            NSArray *answer = [peer ask:@{@"do": @"worlds", @"instance": version} problem:&why];
            [peer close];
            NSMutableArray *worlds = [NSMutableArray new];
            for (NSDictionary *one in Rows(answer)) if (Text(one[@"folder"]).length) [worlds addObject:@{@"name": Text(one[@"folder"]), @"more": Bytes(one[@"size"]), @"size": one[@"size"] ?: @0}];
            OnMain(^{
                CrystallWatchDevice *me = weakSelf;
                if (!me || page.navigationController.topViewController != page) return;
                if (!answer) {
                    Tell(page, why ?: Say(@"gone"));
                    return;
                }
                [me pick:Say(@"worlds.which") rows:worlds note:Say(@"worlds.closed") none:Say(@"worlds.none") then:^(CrystallWatchPick *second, NSInteger which) {
                    NSArray *here = Places([CrystallPC versions]);
                    [weakSelf pick:Say(@"worlds.to_here") rows:here note:Say(@"worlds.newer") none:Say(@"worlds.no_version") then:^(CrystallWatchPick *third, NSInteger target) {
                        NSString *saves = [Text(here[target][@"path"]) stringByAppendingPathComponent:@"saves"], *world = worlds[which][@"name"];
                        [weakSelf move:world size:[worlds[which][@"size"] unsignedLongLongValue] on:third with:^NSString *(CrystallLinkPeer *one, void (^moved)(unsigned long long), NSString **problem) {
                            return [one getWorld:world of:version into:saves moved:moved problem:problem];
                        }];
                    }];
                }];
            });
        });
    }];
}

- (void)putWorld {
    NSMutableArray *worlds = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet new]; // versions may share a folder
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSDictionary *version in [CrystallPC versions]) {
        NSString *saves = [Text(version[@"path"]) stringByAppendingPathComponent:@"saves"];
        if ([seen containsObject:saves]) continue;
        [seen addObject:saves];
        for (NSString *name in [[fm contentsOfDirectoryAtPath:saves error:nil] sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
            NSString *path = [saves stringByAppendingPathComponent:name];
            if ([fm fileExistsAtPath:[path stringByAppendingPathComponent:@"level.dat"]]) [worlds addObject:@{@"name": name, @"more": Text(version[@"name"]), @"path": path}];
        }
    }
    NSArray *there = Places(_versions);
    __weak CrystallWatchDevice *weakSelf = self;
    [self pick:Say(@"worlds.put") rows:worlds note:Say(@"worlds.closed") none:Say(@"worlds.none") then:^(CrystallWatchPick *page, NSInteger which) {
        [weakSelf pick:Say(@"worlds.to_there") rows:there note:Say(@"worlds.newer") none:Say(@"worlds.no_version") then:^(CrystallWatchPick *second, NSInteger target) {
            NSString *path = worlds[which][@"path"], *version = Text(there[target][@"key"]);
            unsigned long long size = SizeOf(path);
            [weakSelf move:worlds[which][@"name"] size:size on:second with:^NSString *(CrystallLinkPeer *one, void (^moved)(unsigned long long), NSString **problem) {
                return [one putWorld:path size:size into:version moved:moved problem:problem];
            }];
        }];
    }];
}

- (void)move:(NSString *)world size:(unsigned long long)size on:(UIViewController *)page with:(NSString *(^)(CrystallLinkPeer *peer, void (^moved)(unsigned long long), NSString **problem))work {
    CrystallWatchPlace *place = self.place;
    __block CrystallLinkPeer *peer = nil;
    __block BOOL stopped = NO;
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:world message:@"0 %" preferredStyle:UIAlertControllerStyleAlert];
    [wait addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        stopped = YES;
        [peer close];
    }]];
    BOOL awake = UIApplication.sharedApplication.idleTimerDisabled;
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    __weak CrystallWatchDevice *weakSelf = self;
    [page presentViewController:wait animated:YES completion:^{
        InBackground(^{
            NSString *why = nil;
            CrystallLinkPeer *one = [place open:NULL why:&why];
            __block int shown = 0;
            OnMain(^{
                peer = one;
                if (stopped) [one close];
            });
            NSString *done = one ? work(one, ^(unsigned long long bytes) {
                int percent = size ? (int) MIN(bytes * 100 / size, 100) : 0;
                if (percent == shown) return;
                shown = percent;
                OnMain(^{ wait.message = [NSString stringWithFormat:@"%d %%", percent]; });
            }, &why) : nil;
            [one close];
            OnMain(^{
                UIApplication.sharedApplication.idleTimerDisabled = awake;
                if (stopped) return;
                [wait dismissViewControllerAnimated:YES completion:^{
                    if (!done) {
                        Tell(page, why ?: Say(@"gone"));
                        return;
                    }
                    CrystallWatchDevice *me = weakSelf;
                    if (me) [me.navigationController popToViewController:me animated:YES];
                    UIAlertController *good = [UIAlertController alertControllerWithTitle:Say(@"worlds.done") message:done preferredStyle:UIAlertControllerStyleAlert];
                    [good addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
                    [me presentViewController:good animated:YES completion:nil];
                }];
            });
        });
    }];
}

#pragma mark The list

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return !_state || self.place.code ? 1 : self.onlyWorlds ? 2 : 4; }
// Without games and versions the worlds come second
- (NSInteger)part:(NSInteger)section { return section == 1 && self.onlyWorlds ? 3 : section; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { section = [self part:section]; return section == 0 ? 1 : section == 1 ? _games.count : section == 2 ? _versions.count : 2; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    section = [self part:section];
    return section == 0 ? Say(@"now") : section == 1 ? (_games.count ? Say(@"games") : nil) : section == 3 ? Say(@"worlds") : _versions.count ? Say(@"versions") : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (self.place.code) return Say(_wants ? @"guest.wait" : @"guest.how");
    if ([self part:section] == 3) return Say(@"worlds.closed");
    return section == 0 && _state && !self.onlyWorlds ? Say(_wants ? @"starting" : @"open") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    NSString *game = Text(_state[@"game"]);
    if (at.section == 0) {
        BOOL ready = Yes(_state[@"streamable"]);
        cell.textLabel.text = !_state ? Say(_lost < 3 ? @"connecting" : self.place.room ? @"far.gone" : @"gone") : game.length ? game : Say(@"nothing");
        cell.detailTextLabel.text = ready ? Say(self.place.code ? @"guest.here" : @"here") : game.length ? Say(@"loading") : nil;
        cell.imageView.image = [UIImage systemImageNamed:ready ? @"play.circle.fill" : @"ipad.and.iphone"];
        cell.detailTextLabel.textColor = ready ? self.view.tintColor : UIColor.secondaryLabelColor;
        cell.selectionStyle = ready ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
        cell.accessibilityTraits = ready ? UIAccessibilityTraitButton : UIAccessibilityTraitNone;
        return cell;
    }
    if ([self part:at.section] == 3) {
        cell.textLabel.text = Say(at.row ? @"worlds.put" : @"worlds.get");
        cell.imageView.image = [UIImage systemImageNamed:at.row ? @"square.and.arrow.up" : @"square.and.arrow.down"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    NSDictionary *one = at.section == 1 ? _games[at.row] : _versions[at.row];
    cell.textLabel.text = Text(one[at.section == 1 ? @"title" : @"name"]);
    cell.detailTextLabel.text = at.section == 1 ? nil : Text(one[@"version"]);
    cell.imageView.image = [UIImage systemImageNamed:at.section == 1 ? @"gamecontroller" : @"cube"];
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    cell.textLabel.textColor = game.length ? UIColor.secondaryLabelColor : UIColor.labelColor;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.section == 0) {
        if (Yes(_state[@"streamable"])) [self play];
        return;
    }
    if ([self part:at.section] == 3) {
        if (at.row) [self putWorld];
        else [self getWorld];
        return;
    }
    if (Text(_state[@"game"]).length) {
        Tell(self, Say(@"busy"));
        return;
    }
    if (at.section == 1) [self start:@{@"do": @"play", @"game": Text(_games[at.row][@"id"])}];
    else [self start:@{@"do": @"play", @"instance": Text(_versions[at.row][@"key"])}];
}

@end

#pragma mark - The devices in the network

@interface CrystallWatchList : UITableViewController <NSNetServiceBrowserDelegate, NSNetServiceDelegate>
@property(nonatomic) BOOL onlyWorlds;
@end

@implementation CrystallWatchList {
    NSNetServiceBrowser *_browser;
    NSMutableArray<NSNetService *> *_services;
    NSMutableArray<CrystallWatchPlace *> *_places;
    BOOL _busy;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = Say(self.onlyWorlds ? @"worlds" : @"title");
    _services = [NSMutableArray new];
    _places = [NSMutableArray new];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    _browser = [NSNetServiceBrowser new];
    _browser.delegate = self;
    [_browser searchForServicesOfType:@"_crystall._tcp" inDomain:@""];
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)dealloc {
    [_browser stop];
    for (NSNetService *service in _services) {
        [service stopMonitoring];
        [service stop];
    }
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)more {
    [_services addObject:service];
    service.delegate = self;
    [service resolveWithTimeout:10];
    [service startMonitoring]; // sharing begins and ends while this list is open
}

static BOOL Shares(NSData *record) {
    NSData *value = record.length ? [NSNetService dictionaryFromTXTRecordData:record][@"share"] : nil;
    return value.length == 1 && *(const char *) value.bytes == '1';
}

- (void)netService:(NSNetService *)service didUpdateTXTRecordData:(NSData *)data {
    for (CrystallWatchPlace *place in _places) if ([place.name isEqualToString:service.name] && place.shares != Shares(data)) {
        place.shares = !place.shares;
        [self.tableView reloadData];
    }
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)more {
    [_services removeObject:service];
    [_places filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(CrystallWatchPlace *place, NSDictionary *b) { return ![place.name isEqualToString:service.name]; }]];
    [self.tableView reloadData];
}

- (void)netServiceDidResolveAddress:(NSNetService *)service {
    for (NSData *data in service.addresses) {
        const struct sockaddr_in *at = data.bytes;
        if (data.length < sizeof(*at) || at->sin_family != AF_INET) continue;
        char text[INET_ADDRSTRLEN];
        if (!inet_ntop(AF_INET, &at->sin_addr, text, sizeof(text)) || !strncmp(text, "127.", 4)) continue;
        CrystallWatchPlace *place = [CrystallWatchPlace new];
        place.name = service.name;
        place.address = @(text);
        place.port = ntohs(at->sin_port);
        place.shares = Shares(service.TXTRecordData);
        // This device is there as well
        if ([[NSString stringWithFormat:@"%s:%d", text, place.port] isEqualToString:[CrystallPC address] ?: @""]) return;
        for (CrystallWatchPlace *old in _places.copy) if ([old.name isEqualToString:place.name]) [_places removeObject:old];
        [_places addObject:place];
        [self.tableView reloadData];
        return;
    }
}

// A code works from everywhere, so it comes first; then the devices of this network and an address. Worlds: without a code
- (NSInteger)part:(NSInteger)section { return self.onlyWorlds ? section : section - 1; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.onlyWorlds ? 2 : 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return [self part:section] == 0 ? MAX(_places.count, 1) : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return [self part:section] == 0 && !self.onlyWorlds ? Say(@"near") : nil; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    NSInteger part = [self part:section];
    return part < 0 ? Say(@"far.how") : part == 0 ? Say(self.onlyWorlds ? @"worlds.how" : @"how") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.textLabel.adjustsFontForContentSizeCategory = cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if ([self part:at.section] < 0) {
        cell.textLabel.text = Say(_busy ? @"connecting" : @"far");
        cell.imageView.image = [UIImage systemImageNamed:@"eye"];
        cell.accessibilityTraits = UIAccessibilityTraitButton;
    } else if ([self part:at.section] == 1) {
        cell.textLabel.text = Say(@"address");
        cell.imageView.image = [UIImage systemImageNamed:@"network"];
    } else if (_places.count) {
        cell.textLabel.text = _places[at.row].name;
        cell.detailTextLabel.text = _places[at.row].shares && !self.onlyWorlds ? Say(@"guest.shares") : nil;
        cell.detailTextLabel.textColor = self.view.tintColor;
        cell.imageView.image = [UIImage systemImageNamed:@"ipad.and.iphone"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = Say(@"search");
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        cell.accessoryView = spinner;
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    NSInteger part = [self part:at.section];
    if (part < 0) {
        if (_busy) return;
        _busy = YES;
        [self askCode:nil wrong:nil];
    } else if (part == 1) [self askAddress];
    else if (at.row < (NSInteger) _places.count) [self connect:_places[at.row]];
}

- (void)askAddress {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:Say(@"address") message:Say(@"address.note") preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"192.168.1.20:51515";
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *weak = ask;
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"crystall.stream.connect", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSArray<NSString *> *parts = [[weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@":"];
        int port = parts.count == 2 ? parts[1].intValue : 51515;
        struct in_addr address;
        if (parts.count > 2 || port < 1 || port > 65535 || inet_pton(AF_INET, parts[0].UTF8String, &address) != 1) {
            Tell(self, Say(@"address.wrong"));
            return;
        }
        CrystallWatchPlace *place = [CrystallWatchPlace new];
        place.name = place.address = parts[0];
        place.port = (uint16_t) port;
        [self connect:place];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}

- (void)connect:(CrystallWatchPlace *)place {
    if (_busy) return;
    _busy = YES;
    InBackground(^{
        CrystallLinkProblem problem = CrystallLinkFine;
        NSString *why = nil;
        CrystallLinkPeer *peer = [place open:&problem why:&why];
        [peer close];
        if (peer) {
            OnMain(^{ [self show:place]; });
        } else if (problem == CrystallLinkNotPaired && !self.onlyWorlds && (place.shares || [place.name isEqualToString:place.address])) {
            // Behind an address there may be either: a device of one's own or somebody who shares
            OnMain(^{ [self askCode:place wrong:nil]; });
        } else if (problem == CrystallLinkNotPaired) {
            [self pair:place];
        } else {
            OnMain(^{
                self->_busy = NO;
                Tell(self, why ?: Say(@"gone"));
            });
        }
    });
}

// Somebody else's device: with the code to watch. One's own is paired as always. Without a place the code says where it is
- (void)askCode:(CrystallWatchPlace *)place wrong:(NSString *)wrong {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:Say(@"guest.title") message:wrong ?: place ? [NSString stringWithFormat:Say(@"guest.message"), place.name] : Say(@"far.message") preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"ABCD-2345";
        field.textAlignment = NSTextAlignmentCenter;
        field.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightMedium];
        field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.spellCheckingType = UITextSpellCheckingTypeNo;
        field.keyboardType = UIKeyboardTypeASCIICapable;
    }];
    // iOS calls every device "iPhone" or "iPad": the player should know who it is
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = Say(@"guest.name");
        field.text = [NSUserDefaults.standardUserDefaults stringForKey:@"crystall.guest.name"];
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.returnKeyType = UIReturnKeyDone;
    }];
    __weak UIAlertController *weak = ask;
    UIAlertAction *watch = [UIAlertAction actionWithTitle:Say(@"guest.here") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *code = weak.textFields.firstObject.text ?: @"";
        NSString *name = [weak.textFields.lastObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [NSUserDefaults.standardUserDefaults setObject:name.length ? name : nil forKey:@"crystall.guest.name"];
        [self.tableView reloadData];
        InBackground(^{
            CrystallLinkProblem problem = CrystallLinkNoInvite;
            NSString *why = nil;
            CrystallWatchPlace *guest = [CrystallWatchPlace new];
            guest.name = place.name;
            guest.address = place.address;
            guest.port = place.port;
            guest.code = code;
            guest.guestName = name.length ? name : nil;
            if (!place) {
                CrystallFarProblem far;
                guest.room = [CrystallFar roomOf:code server:CrystallFar.server problem:&far];
                if (far == CrystallFarServer) why = Say(@"far.server");
            }
            CrystallLinkPeer *peer = place || guest.room ? [guest open:&problem why:&why] : nil;
            if (peer && !place) {
                NSDictionary *state = [peer ask:@{@"do": @"state"} problem:NULL];
                guest.name = [state isKindOfClass:NSDictionary.class] && Text(state[@"name"]).length ? Text(state[@"name"]) : Say(@"guest.title");
            }
            if (!peer && guest.room && problem == CrystallLinkUnreachable && !why) why = Say(@"far.gone");
            [peer close];
            OnMain(^{
                if (peer) [self show:guest];
                else if (problem == CrystallLinkNoInvite && !why) [self askCode:place wrong:Say(@"guest.wrong")];
                else {
                    self->_busy = NO;
                    [self.tableView reloadData];
                    Tell(self, why ?: Say(@"gone"));
                }
            });
        });
    }];
    [ask addAction:watch];
    ask.preferredAction = watch;
    if (place) [ask addAction:[UIAlertAction actionWithTitle:Say(@"guest.mine") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { InBackground(^{ [self pair:place]; }); }]];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        self->_busy = NO;
        [self.tableView reloadData];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}

- (void)show:(CrystallWatchPlace *)place {
    _busy = NO;
    [self.tableView reloadData];
    CrystallWatchDevice *device = [[CrystallWatchDevice alloc] initWithStyle:UITableViewStyleInsetGrouped];
    device.place = place;
    device.onlyWorlds = self.onlyWorlds;
    [self.navigationController pushViewController:device animated:YES];
}

// In the background: this device shows the code, the player types it on the other one
- (void)pair:(CrystallWatchPlace *)place {
    CrystallLinkPeer *peer = [CrystallLinkPeer connectTo:place.address port:place.port identity:[CrystallPC identity] key:nil problem:NULL];
    if (!peer) {
        OnMain(^{
            self->_busy = NO;
            Tell(self, Say(@"gone"));
        });
        return;
    }
    __block BOOL stopped = NO;
    __block UIAlertController *shown;
    NSString *code = [NSString stringWithFormat:@"%@ %@", [peer.code substringToIndex:3], [peer.code substringFromIndex:3]];
    OnMain(^{
        shown = [UIAlertController alertControllerWithTitle:code message:[NSString stringWithFormat:Say(@"code"), place.name] preferredStyle:UIAlertControllerStyleAlert];
        [shown addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
            stopped = YES;
            [peer close];
        }]];
        [self presentViewController:shown animated:YES completion:nil];
    });
    NSString *why = nil;
    id answer = [peer ask:@{@"do": @"pair", @"name": UIDevice.currentDevice.name} problem:&why];
    if (answer) [CrystallPC keep:peer.pairKey as:Account(peer.identity)];
    [peer close];
    OnMain(^{
        self->_busy = NO;
        if (stopped) return;
        [shown dismissViewControllerAnimated:YES completion:^{
            if (answer) [self show:place];
            else Tell(self, why ?: Say(@"gone"));
        }];
    });
}

@end

@implementation CrystallWatch

+ (void)openFrom:(UIViewController *)presenter { [self open:NO from:presenter]; }
+ (void)openWorldsFrom:(UIViewController *)presenter { [self open:YES from:presenter]; }

+ (void)open:(BOOL)worlds from:(UIViewController *)presenter {
    CrystallWatchList *list = [[CrystallWatchList alloc] initWithStyle:UITableViewStyleInsetGrouped];
    list.onlyWorlds = worlds;
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:list];
    screen.modalPresentationStyle = UIModalPresentationFormSheet;
    [presenter presentViewController:screen animated:YES completion:nil];
}

@end
