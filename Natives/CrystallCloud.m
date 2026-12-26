#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "ContentBrowserViewController.h"
#import "CrystallCloud.h"
#import "CrystallShortcuts.h"
#import "PLProfiles.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

// Implemented in CrystallShortcuts.m
@interface CrystallShortcuts (Cloud)
+ (NSString *)gameDirForProfile:(NSDictionary *)profile;
+ (NSArray<NSDictionary *> *)worldsForProfile:(NSDictionary *)profile;
@end

// In the folder: "<name> <id>.json" with {id, name, rev, file, device, date, size, version}, and the zip that it names.
// Every save has a zip of its own, so the two can arrive on the other device in any order.
static NSString *const CLFolder = @"crystall.cloud.folder"; // a bookmark
static NSString *const CLWorlds = @"crystall.cloud.worlds"; // {id: {path, rev, stamp}}, as it was when both sides were the same
static NSString *const CLInside = @"Crystall Worlds";

static void (^changedBlock)(void);
static NSMutableDictionary<NSString *, NSString *> *states; // by id
static NSArray<NSDictionary *> *there;                      // the last look into the folder
static NSString *problem;
static BOOL playing, waiting;

static dispatch_queue_t CLQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        states = [NSMutableDictionary new];
        queue = dispatch_queue_create("crystall.cloud", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    return queue;
}

static void CLTell(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ if (changedBlock) changedBlock(); });
}

static void CLState(NSString *number, NSString *text) {
    @synchronized (CrystallCloud.class) { states[number] = text; }
    CLTell();
}

#pragma mark - What is linked

static NSDictionary *CLLinks(void) { return [NSUserDefaults.standardUserDefaults dictionaryForKey:CLWorlds] ?: @{}; }

static void CLLink(NSString *number, NSDictionary *link) {
    @synchronized (CrystallCloud.class) {
        NSMutableDictionary *all = CLLinks().mutableCopy;
        all[number] = link;
        [NSUserDefaults.standardUserDefaults setObject:all forKey:CLWorlds];
    }
}

// Crystall's folder has another path after an update: only what follows it is kept
static NSString *CLShort(NSString *path) {
    NSString *home = [@(getenv("AME_HOME")) stringByAppendingString:@"/"];
    return [path hasPrefix:home] ? [path substringFromIndex:home.length] : path;
}
static NSString *CLLong(NSString *path) { return [path hasPrefix:@"/"] ? path : [@(getenv("AME_HOME")) stringByAppendingPathComponent:path]; }

// Tells whether a world was played: its newest change and its size
static NSString *CLStamp(NSString *path) {
    NSFileManager *fm = NSFileManager.defaultManager;
    unsigned long long size = 0;
    NSTimeInterval newest = 0;
    for (NSString *file in [fm enumeratorAtPath:path]) {
        if ([file.lastPathComponent isEqualToString:@"session.lock"]) continue;
        NSDictionary *about = [fm attributesOfItemAtPath:[path stringByAppendingPathComponent:file] error:nil];
        if (![about.fileType isEqualToString:NSFileTypeRegular]) continue;
        size += about.fileSize;
        newest = MAX(newest, about.fileModificationDate.timeIntervalSince1970);
    }
    return newest > 0 ? [NSString stringWithFormat:@"%.0f %llu", newest, size] : nil;
}

#pragma mark - The folder

static NSURL *CLRoot(void) {
    NSData *bookmark = [NSUserDefaults.standardUserDefaults dataForKey:CLFolder];
    if (!bookmark) return nil;
    BOOL old = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:0 relativeToURL:nil bookmarkDataIsStale:&old error:nil];
    if (url && old && [url startAccessingSecurityScopedResource]) {
        NSData *fresh = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
        if (fresh) [NSUserDefaults.standardUserDefaults setObject:fresh forKey:CLFolder];
        [url stopAccessingSecurityScopedResource];
    }
    return url;
}

// Reads a file of the folder. One that is only in iCloud is loaded first; without internet that must not take forever
static BOOL CLRead(NSURL *url, double seconds, NSError **error, BOOL (^use)(NSURL *file)) {
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    __block BOOL done = NO;
    __block BOOL over = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (!over) [coordinator cancel];
    });
    [NSFileManager.defaultManager startDownloadingUbiquitousItemAtURL:url error:nil];
    NSError *problem = nil;
    [coordinator coordinateReadingItemAtURL:url options:0 error:&problem byAccessor:^(NSURL *file) {
        over = YES;
        done = use(file);
    }];
    over = YES;
    if (error) *error = problem;
    return done;
}

static BOOL CLWrite(NSURL *url, NSFileCoordinatorWritingOptions how, NSError **error, BOOL (^use)(NSURL *file, NSError **error)) {
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    __block BOOL done = NO;
    __block NSError *inner = nil;
    NSError *outer = nil;
    [coordinator coordinateWritingItemAtURL:url options:how error:&outer byAccessor:^(NSURL *file) {
        NSError *e = nil;
        done = use(file, &e);
        inner = e;
    }];
    if (error) *error = outer ?: inner;
    return done;
}

// The worlds in the folder
static NSArray<NSDictionary *> *CLLook(NSURL *folder) {
    NSMutableDictionary<NSString *, NSDictionary *> *found = [NSMutableDictionary new];
    for (NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil]) {
        NSString *name = entry;
        // Not on this device yet: ".name.json.icloud"
        if ([name hasPrefix:@"."] && [name hasSuffix:@".icloud"]) name = [name substringWithRange:NSMakeRange(1, name.length - 8)];
        if (![name.pathExtension isEqualToString:@"json"]) continue;
        __block NSData *text = nil;
        CLRead([folder URLByAppendingPathComponent:name], 20, nil, ^BOOL(NSURL *file) { text = [NSData dataWithContentsOfURL:file]; return text != nil; });
        NSDictionary *about = text ? [NSJSONSerialization JSONObjectWithData:text options:0 error:nil] : nil;
        if (![about isKindOfClass:NSDictionary.class] || ![about[@"id"] isKindOfClass:NSString.class] || ![about[@"name"] isKindOfClass:NSString.class] ||
            ![about[@"file"] isKindOfClass:NSString.class] || [about[@"file"] containsString:@"/"] || ![about[@"rev"] isKindOfClass:NSNumber.class]) continue;
        NSDictionary *other = found[about[@"id"]];
        if (other && [other[@"rev"] compare:about[@"rev"]] != NSOrderedAscending) continue;
        NSMutableDictionary *one = about.mutableCopy;
        one[@"json"] = name;
        found[about[@"id"]] = one;
    }
    return [found.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
}

#pragma mark - Both ways

static NSString *CLNow(void) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"yyyy-MM-dd HH.mm";
    return [format stringFromDate:NSDate.date];
}

static NSString *CLWhy(NSError *error) {
    return [NSString stringWithFormat:localize(@"crystall.cloud.failed", nil), error.localizedDescription ?: @"?"];
}

// Puts a world into the folder. before: what is there of it, nil for the first time
static BOOL CLPut(NSURL *folder, NSString *number, NSDictionary *link, NSDictionary *before) {
    NSString *path = CLLong(link[@"path"]), *name = path.lastPathComponent, *stamp = CLStamp(path);
    if (!stamp) return NO;
    CLState(number, localize(@"crystall.cloud.putting", nil));
    long long rev = [before[@"rev"] longLongValue] + 1;
    NSString *base = [NSString stringWithFormat:@"%@ %@", name, [number substringToIndex:8]], *zip = [NSString stringWithFormat:@"%@ %lld.zip", base, rev];
    __block NSError *error = nil;
    __block BOOL done = NO;
    __block unsigned long long size = 0;
    NSError *outer = nil;
    // iOS packs a folder by itself when it is read "for uploading"
    [[[NSFileCoordinator alloc] initWithFilePresenter:nil] coordinateReadingItemAtURL:[NSURL fileURLWithPath:path isDirectory:YES] options:NSFileCoordinatorReadingForUploading error:&outer byAccessor:^(NSURL *packed) {
        size = [NSFileManager.defaultManager attributesOfItemAtPath:packed.path error:nil].fileSize;
        NSError *e = nil;
        done = size > 0 && CLWrite([folder URLByAppendingPathComponent:zip], NSFileCoordinatorWritingForReplacing, &e, ^BOOL(NSURL *file, NSError **why) {
            [NSFileManager.defaultManager removeItemAtURL:file error:nil];
            return [NSFileManager.defaultManager copyItemAtURL:packed toURL:file error:why];
        });
        error = e;
    }];
    // Played in the meantime: that zip may be half old and half new
    if (done && ![CLStamp(path) isEqualToString:stamp]) {
        done = NO;
        error = nil;
    }
    if (done) {
        NSDictionary *about = @{@"id": number, @"name": name, @"rev": @(rev), @"file": zip, @"device": UIDevice.currentDevice.name ?: @"", @"date": @(NSDate.date.timeIntervalSince1970), @"size": @(size),
            @"version": link[@"version"] ?: @""};
        NSData *text = [NSJSONSerialization dataWithJSONObject:about options:NSJSONWritingPrettyPrinted error:nil];
        NSError *e = nil;
        done = CLWrite([folder URLByAppendingPathComponent:[base stringByAppendingPathExtension:@"json"]], NSFileCoordinatorWritingForReplacing, &e, ^BOOL(NSURL *file, NSError **why) {
            return [text writeToURL:file options:NSDataWritingAtomic error:why];
        });
        error = e;
    }
    if (!done) {
        CLWrite([folder URLByAppendingPathComponent:zip], NSFileCoordinatorWritingForDeleting, nil, ^BOOL(NSURL *file, NSError **why) { return [NSFileManager.defaultManager removeItemAtURL:file error:why]; });
        if (outer || error) {
            NSLog(@"[Cloud] %@ was not saved: %@", name, outer ?: error);
            CLState(number, CLWhy(outer ?: error));
        } else CLState(number, localize(@"crystall.cloud.later", nil));
        return NO;
    }
    NSMutableDictionary *now = link.mutableCopy;
    now[@"rev"] = @(rev);
    now[@"stamp"] = stamp;
    CLLink(number, now);
    // The one before is not needed any more
    for (NSString *old in @[before[@"file"] ?: @"", before[@"json"] ?: @""]) {
        if (!old.length || [old isEqualToString:zip] || [old isEqualToString:[base stringByAppendingPathExtension:@"json"]]) continue;
        CLWrite([folder URLByAppendingPathComponent:old], NSFileCoordinatorWritingForDeleting, nil, ^BOOL(NSURL *file, NSError **why) { return [NSFileManager.defaultManager removeItemAtURL:file error:why]; });
    }
    NSLog(@"[Cloud] Saved %@ (%llu bytes)", name, size);
    CLState(number, localize(@"crystall.cloud.same", nil));
    return YES;
}

// Moves a world away, to where the last few replaced ones are kept
static BOOL CLAway(NSString *path) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [@(getenv("AME_HOME")) stringByAppendingPathComponent:@"world-backups"];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target = [root stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %@", CLNow(), path.lastPathComponent]];
    for (int n = 2; [fm fileExistsAtPath:target]; n++) target = [root stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %@ (%d)", CLNow(), path.lastPathComponent, n]];
    if (![fm moveItemAtPath:path toPath:target error:nil]) return NO;
    // Their names begin with the date
    NSArray *all = [[fm contentsOfDirectoryAtPath:root error:nil] sortedArrayUsingSelector:@selector(compare:)];
    for (NSUInteger i = 0; i + 5 < all.count; i++) [fm removeItemAtPath:[root stringByAppendingPathComponent:all[i]] error:nil];
    return YES;
}

// Takes a world out of the folder. saves: where a new one goes; link: the one it replaces
static BOOL CLTake(NSURL *folder, NSDictionary *about, NSDictionary *link, NSString *saves, BOOL both) {
    NSString *number = about[@"id"];
    CLState(number, localize(@"crystall.cloud.taking", nil));
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *path = link ? CLLong(link[@"path"]) : nil, *work = [@(getenv("AME_HOME")) stringByAppendingPathComponent:@"cache/cloud"];
    if (path) saves = path.stringByDeletingLastPathComponent;
    [fm removeItemAtPath:work error:nil];
    [fm createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
    __block NSString *made = nil, *why = nil;
    NSError *error = nil;
    CLRead([folder URLByAppendingPathComponent:about[@"file"]], 600, &error, ^BOOL(NSURL *file) {
        NSString *text = nil;
        made = [ContentBrowserViewController extractWorld:file.path name:about[@"name"] into:work error:&text];
        why = text;
        return made != nil;
    });
    if (!made) {
        // Its description can be here before the world itself
        BOOL missing = !why || error;
        if (!missing) NSLog(@"[Cloud] %@ was not unpacked: %@", about[@"name"], why);
        CLState(number, missing ? localize(@"crystall.cloud.waiting", nil) : [NSString stringWithFormat:localize(@"crystall.cloud.failed", nil), why]);
        [fm removeItemAtPath:work error:nil];
        return NO;
    }
    NSString *fresh = [work stringByAppendingPathComponent:made];
    BOOL done = NO;
    @synchronized (CLWorlds) {
        if (playing) {
            CLState(number, localize(@"crystall.cloud.later", nil));
        } else {
            [fm createDirectoryAtPath:saves withIntermediateDirectories:YES attributes:nil error:nil];
            if (path && both) {
                // Played on both devices: this device's one stays as a world of its own
                NSString *own = [NSString stringWithFormat:@"%@ (%@ %@)", path.lastPathComponent, UIDevice.currentDevice.model, CLNow()];
                done = [fm moveItemAtPath:path toPath:[saves stringByAppendingPathComponent:own] error:&error];
            } else done = !path || ![fm fileExistsAtPath:path] || CLAway(path);
            NSString *target = path;
            if (!target) {
                target = [saves stringByAppendingPathComponent:made];
                for (int n = 2; [fm fileExistsAtPath:target]; n++) target = [saves stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ (%d)", made, n]];
            }
            done = done && [fm moveItemAtPath:fresh toPath:target error:&error];
            if (done) {
                CLLink(number, @{@"path": CLShort(target), @"rev": about[@"rev"], @"stamp": CLStamp(target) ?: @"", @"version": [about[@"version"] isKindOfClass:NSString.class] ? about[@"version"] : @""});
                NSLog(@"[Cloud] Took %@ from %@", about[@"name"], about[@"device"]);
                CLState(number, localize(both ? @"crystall.cloud.both" : @"crystall.cloud.same", nil));
            } else CLState(number, CLWhy(error));
        }
    }
    [fm removeItemAtPath:work error:nil];
    return done;
}

// put: only this device's changes (after the game). Runs on the queue
static void CLRun(BOOL put) {
    NSURL *root = CLRoot();
    if (!root) return;
    BOOL scoped = [root startAccessingSecurityScopedResource];
    NSURL *folder = [root.lastPathComponent isEqualToString:CLInside] ? root : [root URLByAppendingPathComponent:CLInside isDirectory:YES];
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:&error]) {
        @synchronized (CrystallCloud.class) { problem = CLWhy(error); }
        CLTell();
        if (scoped) [root stopAccessingSecurityScopedResource];
        return;
    }
    NSArray<NSDictionary *> *all = CLLook(folder);
    @synchronized (CrystallCloud.class) {
        there = all;
        problem = nil;
    }
    CLTell();
    NSMutableDictionary<NSString *, NSDictionary *> *known = [NSMutableDictionary new];
    for (NSDictionary *about in all) known[about[@"id"]] = about;
    NSDictionary *links = CLLinks();
    for (NSString *number in links) {
        NSDictionary *link = links[number], *about = known[number];
        NSString *path = CLLong(link[@"path"]);
        // Deleted here: it stays in the folder, and can be taken from there again
        if (![NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"level.dat"]]) {
            CLLink(number, nil);
            continue;
        }
        BOOL mine = ![CLStamp(path) isEqual:link[@"stamp"]];
        BOOL other = [about[@"rev"] longLongValue] > [link[@"rev"] longLongValue];
        if (other && !put) CLTake(folder, about, link, nil, mine);
        else if (!other && (mine || !about)) CLPut(folder, number, link, about ?: @{@"rev": link[@"rev"] ?: @0});
        else if (!other) CLState(number, localize(@"crystall.cloud.same", nil));
    }
    all = CLLook(folder);
    @synchronized (CrystallCloud.class) { there = all; }
    CLTell();
    if (scoped) [root stopAccessingSecurityScopedResource];
}

#pragma mark - The page

@interface CrystallCloud () <UIDocumentPickerDelegate>
@end

@implementation CrystallCloud {
    NSArray<NSDictionary *> *_here, *_others;
    void (^_before)(void);
}

+ (void (^)(void))changed { return changedBlock; }
+ (void)setChanged:(void (^)(void))changed { changedBlock = [changed copy]; }

+ (NSString *)line {
    @synchronized (self) {
        if (problem) return problem;
        for (NSString *number in states) {
            NSString *state = states[number];
            NSString *path = CLLinks()[number][@"path"];
            if (path && ![state isEqualToString:localize(@"crystall.cloud.same", nil)]) return [NSString stringWithFormat:@"%@: %@", path.lastPathComponent, state];
        }
    }
    NSUInteger count = CLLinks().count;
    return count ? [NSString stringWithFormat:localize(@"crystall.cloud.count", nil), (int)count] : nil;
}

+ (void)sync {
    if (playing || !CLRoot()) return;
    dispatch_queue_t queue = CLQueue();
    @synchronized (self) {
        if (waiting) return;
        waiting = YES;
    }
    dispatch_async(queue, ^{
        @synchronized (CrystallCloud.class) { waiting = NO; }
        CLRun(NO);
    });
}

+ (void)gameStarts { @synchronized (CLWorlds) { playing = YES; } }

+ (void)saveAfterGame {
    if (!playing || !CLLinks().count || !CLRoot()) return;
    BOOL any = NO;
    NSDictionary *links = CLLinks();
    for (NSString *number in links) if (![CLStamp(CLLong(links[number][@"path"])) isEqual:links[number][@"stamp"]]) any = YES;
    if (!any) return;
    NSLog(@"[Cloud] Saving what was played");
    UIBackgroundTaskIdentifier task = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:nil];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(CLQueue(), ^{
        CLRun(YES);
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 24 * NSEC_PER_SEC));
    if (task != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:task];
}

+ (void)openFrom:(UIViewController *)presenter {
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:[[self alloc] initWithStyle:UITableViewStyleInsetGrouped]];
    screen.modalPresentationStyle = UIModalPresentationFormSheet;
    [presenter presentViewController:screen animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = localize(@"crystall.cloud", nil);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(again) forControlEvents:UIControlEventValueChanged];
    _before = changedBlock;
    __weak CrystallCloud *weakSelf = self;
    void (^before)(void) = _before;
    CrystallCloud.changed = ^{
        if (before) before();
        [weakSelf look];
    };
    [self look];
    [CrystallCloud sync];
}

- (void)dealloc { CrystallCloud.changed = _before; }
- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)again {
    [CrystallCloud sync];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self.refreshControl endRefreshing]; });
}

- (void)look {
    NSDictionary *links = CLLinks();
    NSMutableDictionary<NSString *, NSString *> *linked = [NSMutableDictionary new];
    // The same folder can be reached by two ways
    for (NSString *number in links) linked[CLLong(links[number][@"path"]).stringByResolvingSymlinksInPath] = number;
    NSMutableArray *here = [NSMutableArray new], *others = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet new];
    NSDictionary *profiles = PLProfiles.current.profiles;
    for (NSString *key in [profiles.allKeys sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        NSDictionary *profile = profiles[key];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        NSString *saves = [[CrystallShortcuts gameDirForProfile:profile] stringByAppendingPathComponent:@"saves"];
        if ([seen containsObject:saves.stringByResolvingSymlinksInPath]) continue;
        [seen addObject:saves.stringByResolvingSymlinksInPath];
        for (NSDictionary *world in [CrystallShortcuts worldsForProfile:profile]) {
            NSString *path = [saves stringByAppendingPathComponent:world[@"folder"]], *number = linked[path.stringByResolvingSymlinksInPath];
            NSString *version = [profile[@"lastVersionId"] isKindOfClass:NSString.class] ? profile[@"lastVersionId"] : @"";
            NSString *state = nil;
            @synchronized (CrystallCloud.class) { state = number ? states[number] : nil; }
            [here addObject:@{@"name": world[@"folder"], @"path": path, @"version": version, @"icon": world[@"icon"], @"id": number ?: @"", @"text": number ? state ?: @"…" : key}];
        }
    }
    @synchronized (CrystallCloud.class) {
        for (NSDictionary *about in there) if (!links[about[@"id"]]) [others addObject:about];
    }
    _here = here;
    _others = others;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return CLRoot() ? 3 : 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : MAX((NSInteger)(section == 1 ? _here : _others).count, 1); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return section ? localize(section == 1 ? @"crystall.cloud.here" : @"crystall.cloud.there", nil) : nil; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        NSString *wrong;
        @synchronized (CrystallCloud.class) { wrong = problem; }
        return wrong ?: localize(CLRoot() ? @"crystall.cloud.folder_text" : @"crystall.cloud.start", nil);
    }
    return localize(section == 1 ? @"crystall.cloud.here_text" : @"crystall.cloud.there_text", nil);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:at.section == 0 ? UITableViewCellStyleValue1 : UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 0;
    if (at.section == 0) {
        NSURL *root = CLRoot();
        cell.textLabel.text = localize(root ? @"crystall.cloud.folder" : @"crystall.cloud.choose", nil);
        cell.detailTextLabel.text = root.lastPathComponent;
        cell.imageView.image = [UIImage systemImageNamed:@"icloud"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    NSArray<NSDictionary *> *list = at.section == 1 ? _here : _others;
    if (!list.count) {
        cell.textLabel.text = localize(at.section == 1 ? @"crystall.cloud.here_none" : @"crystall.cloud.there_none", nil);
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSDictionary *world = list[at.row];
    cell.textLabel.text = world[@"name"];
    cell.textLabel.numberOfLines = 0;
    if (at.section == 1) {
        cell.detailTextLabel.text = world[@"text"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *view = [UISwitch new];
        view.on = [world[@"id"] length] > 0;
        view.tag = at.row;
        view.accessibilityLabel = world[@"name"];
        [view addTarget:self action:@selector(turn:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = view;
    } else {
        NSString *state;
        @synchronized (CrystallCloud.class) { state = states[world[@"id"]]; }
        NSString *date = [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[world[@"date"] doubleValue]] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
        NSString *size = [NSByteCountFormatter stringFromByteCount:[world[@"size"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
        cell.detailTextLabel.text = state ?: [NSString stringWithFormat:@"%@ · %@ · %@", world[@"device"], date, size];
        cell.imageView.image = [UIImage systemImageNamed:@"icloud.and.arrow.down"];
    }
    return cell;
}

- (void)turn:(UISwitch *)view {
    if (view.tag >= (NSInteger)_here.count) return;
    NSDictionary *world = _here[view.tag];
    if (view.on) CLLink(NSUUID.UUID.UUIDString, @{@"path": CLShort(world[@"path"]), @"rev": @0, @"stamp": @"", @"version": world[@"version"]});
    else if ([world[@"id"] length]) CLLink(world[@"id"], nil);
    [self look];
    [CrystallCloud sync];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    if (at.section == 0) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder]];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else if (at.section == 2 && at.row < (NSInteger)_others.count) {
        NSDictionary *about = _others[at.row], *profile = PLProfiles.current.selectedProfile;
        if (!profile) return;
        NSString *saves = [[CrystallShortcuts gameDirForProfile:profile] stringByAppendingPathComponent:@"saves"];
        CLState(about[@"id"], localize(@"crystall.cloud.taking", nil));
        dispatch_async(CLQueue(), ^{
            if (CLLinks()[about[@"id"]]) return;
            NSURL *root = CLRoot();
            BOOL scoped = [root startAccessingSecurityScopedResource];
            if (root) CLTake([root.lastPathComponent isEqualToString:CLInside] ? root : [root URLByAppendingPathComponent:CLInside isDirectory:YES], about, nil, saves, NO);
            if (scoped) [root stopAccessingSecurityScopedResource];
        });
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *error = nil;
    NSData *bookmark = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&error];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!bookmark) {
        showDialog(localize(@"Error", nil), error.localizedDescription);
        return;
    }
    [NSUserDefaults.standardUserDefaults setObject:bookmark forKey:CLFolder];
    [self look];
    [CrystallCloud sync];
}

@end
