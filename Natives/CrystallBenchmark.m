#import "CrystallBenchmark.h"
#import "CrystallQuickInstall.h"
#import "CrystallShortcuts.h"
#import "LauncherPreferences.h"
#import "PLProfiles.h"
#import "config.h"
#import "environ.h"
#import "utils.h"

#define fm NSFileManager.defaultManager

@interface CrystallShortcuts (Benchmark)
+ (NSString *)playLinkFor:(NSString *)profileName world:(NSString *)world;
@end

typedef NS_ENUM(NSInteger, Part) { PartResults, PartSettings, PartShaders, PartLength, PartStart, Parts };
static const NSUInteger MostPacks = 8;

static NSString *Say(NSString *key) { return localize([@"crystall.bench." stringByAppendingString:key], nil); }

static NSString *Folder(NSString *gameDir) { return [gameDir stringByAppendingPathComponent:@".crystall-benchmark"]; }

static NSDictionary *Read(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [object isKindOfClass:NSDictionary.class] ? object : nil;
}

static NSString *Text(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static double Number(id value) { return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : 0; }

// What a test changes. The mod puts it back at the end; when the game closed in the middle, Crystall does (PutBack)
static NSArray<NSString *> *Kept(void) { return @[@"options.txt", @"config/crystall-metal.properties", @"config/iris.properties"]; }

static void Keep(NSString *gameDir) {
    NSString *copy = [Folder(gameDir) stringByAppendingPathComponent:@"before"];
    [fm removeItemAtPath:copy error:nil];
    [fm createDirectoryAtPath:copy withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *file in Kept())
        [fm copyItemAtPath:[gameDir stringByAppendingPathComponent:file] toPath:[copy stringByAppendingPathComponent:file.lastPathComponent] error:nil];
}

static void PutBack(NSString *gameDir) {
    NSString *copy = [Folder(gameDir) stringByAppendingPathComponent:@"before"];
    if (![fm fileExistsAtPath:copy]) return;
    if (Text(Read([Folder(gameDir) stringByAppendingPathComponent:@"result.json"])[@"running"]).length) {
        for (NSString *file in Kept()) {
            NSData *old = [NSData dataWithContentsOfFile:[copy stringByAppendingPathComponent:file.lastPathComponent]];
            if (old) [old writeToFile:[gameDir stringByAppendingPathComponent:file] atomically:YES];
        }
    }
    [fm removeItemAtPath:copy error:nil];
}

// Who draws, how large and how far: without it nobody can tell later what the numbers mean
static void NoteDevice(NSString *gameDir) {
    NSString *key = Text([PLProfiles resolveKeyForCurrentProfile:@"renderer"]);
    NSDictionary *names = @{@ RENDERER_NAME_GL4ES: @"gl4es", @ RENDERER_NAME_MTL_ANGLE: @"ANGLE", @ RENDERER_NAME_MOBILEGLUES: @"MobileGlues", @ RENDERER_NAME_VK_ZINK: @"Zink"};
    // The mod is only there while it draws (useMetalMod)
    BOOL metal = [fm fileExistsAtPath:[gameDir stringByAppendingPathComponent:@"mods/crystall-metal.jar"]];
    int distance = 0;
    for (NSString *line in [[NSString stringWithContentsOfFile:[gameDir stringByAppendingPathComponent:@"options.txt"] encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"])
        if ([line hasPrefix:@"renderDistance:"]) distance = [line substringFromIndex:15].intValue;
    CGSize screen = UIScreen.mainScreen.nativeBounds.size;
    double size = getPrefFloat(@"video.resolution");
    // How large the world itself is drawn, when somebody chose that in the Crystall mod. 0: it changes by itself
    int world = 0;
    if (metal) for (NSString *line in [[NSString stringWithContentsOfFile:[gameDir stringByAppendingPathComponent:@"config/crystall-fast.properties"] encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"])
        if ([line hasPrefix:@"scale="]) world = MIN([line substringFromIndex:6].intValue, 100);
    NSDictionary *device = @{@"world": @(MAX(world, 0)), @"renderer": metal ? @"Crystall Metal" : names[key] ?: @"OpenGL", @"resolution": @(size), @"distance": @(distance),
        @"width": @(lround(MAX(screen.width, screen.height) * size / 100)), @"height": @(lround(MIN(screen.width, screen.height) * size / 100))};
    [[NSJSONSerialization dataWithJSONObject:device options:0 error:nil] writeToFile:[Folder(gameDir) stringByAppendingPathComponent:@"device.json"] atomically:YES];
}

@implementation CrystallBenchmark {
    NSArray<NSDictionary *> *_settings; // id, name, view, fancy
    NSArray<NSString *> *_packs;
    NSMutableSet<NSString *> *_chosen;  // ids of settings, files of packs
    NSDictionary *_report, *_device;
    NSString *_problem, *_packProblem;
    NSInteger _length;
}

+ (void)openFrom:(UIViewController *)presenter {
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:[[self alloc] initWithStyle:UITableViewStyleInsetGrouped]];
    screen.modalPresentationStyle = UIModalPresentationFormSheet;
    [presenter presentViewController:screen animated:YES completion:nil];
}

#pragma mark The start of the game

+ (NSString *)jarFor:(NSString *)mc {
    NSString *build = @{@"1.21.11": @"crystall-bench.jar", @"1.21.10": @"crystall-bench-1.21.10.jar", @"1.21.9": @"crystall-bench-1.21.10.jar",
        @"1.21.8": @"crystall-bench-1.21.8.jar", @"1.21.7": @"crystall-bench-1.21.8.jar", @"1.21.6": @"crystall-bench-1.21.8.jar"}[mc ?: @""];
    NSString *path = build ? [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[@"metal" stringByAppendingPathComponent:build]] : nil;
    return path && [fm fileExistsAtPath:path] ? path : nil;
}

+ (NSString *)prepareLaunchIn:(NSString *)gameDir {
    NSString *installed = [gameDir stringByAppendingPathComponent:@"mods/crystall-bench.jar"];
    [fm removeItemAtPath:installed error:nil];
    PutBack(gameDir);
    // A file, as switching on JIT can start Crystall anew. An old one no longer counts: that start failed
    NSString *plan = [Folder(gameDir) stringByAppendingPathComponent:@"plan.json"], *asked = [Folder(gameDir) stringByAppendingPathComponent:@"asked"];
    NSDate *when = [fm attributesOfItemAtPath:asked error:nil].fileModificationDate;
    NSString *mc = [NSString stringWithContentsOfFile:asked encoding:NSUTF8StringEncoding error:nil];
    [fm removeItemAtPath:asked error:nil];
    NSString *jar = when && fabs(when.timeIntervalSinceNow) < 900 ? [self jarFor:mc] : nil;
    if (!jar || ![fm fileExistsAtPath:plan]) return nil;
    NSError *error;
    if (![fm copyItemAtPath:jar toPath:installed error:&error]) {
        NSLog(@"[Benchmark] The mod could not be added: %@", error.localizedDescription);
        return nil;
    }
    Keep(gameDir);
    NoteDevice(gameDir);
    // The mod notes with every test how warm the device was
    NSString *heat = [Folder(gameDir) stringByAppendingPathComponent:@"heat"];
    void (^note)(void) = ^{
        [@(NSProcessInfo.processInfo.thermalState).stringValue writeToFile:heat atomically:YES encoding:NSUTF8StringEncoding error:nil];
    };
    note();
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) { note(); }];
    NSLog(@"[Benchmark] Starting with %@", jar.lastPathComponent);
    return plan;
}

#pragma mark The page

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = Say(@"title");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    [self readOnly:NO];
}

// Only looking, as while a game runs, leaves what a benchmark that broke off changed for later
- (void)readOnly:(BOOL)looking {
    double gigabytes = NSProcessInfo.processInfo.physicalMemory / 1e9;
    int size = gigabytes > 7 ? 2 : gigabytes > 5 ? 1 : 0;
    _settings = @[
        @{@"id": @"fast", @"name": Say(@"fast"), @"view": @[@4, @5, @6][size], @"fancy": @NO},
        @{@"id": @"balanced", @"name": Say(@"balanced"), @"view": @[@6, @8, @9][size], @"fancy": @YES},
        @{@"id": @"beautiful", @"name": Say(@"beautiful"), @"view": @[@9, @12, @14][size], @"fancy": @YES},
    ];
    _length = 1;

    NSString *gameDir = [CrystallQuickInstall gameFolder];
    if (!looking) PutBack(gameDir);
    _report = Read([Folder(gameDir) stringByAppendingPathComponent:@"result.json"]);
    if (![_report[@"results"] isKindOfClass:NSArray.class]) _report = nil;
    _device = _report ? Read([Folder(gameDir) stringByAppendingPathComponent:@"device.json"]) : nil;

    NSDictionary *target = [CrystallQuickInstall targetOfSelectedProfile];
    if (![target[@"loader"] isEqualToString:@"fabric"] || ![self.class jarFor:target[@"mc"]])
        _problem = [NSString stringWithFormat:Say(@"needs"), Text(PLProfiles.current.selectedProfile[@"name"]).length ? PLProfiles.current.selectedProfile[@"name"] : @"Minecraft"];

    NSMutableArray *packs = [NSMutableArray new];
    NSString *folder = [gameDir stringByAppendingPathComponent:@"shaderpacks"];
    for (NSString *file in [[fm contentsOfDirectoryAtPath:folder error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)])
        if ([file.pathExtension.lowercaseString isEqualToString:@"zip"] || [fm fileExistsAtPath:[NSString pathWithComponents:@[folder, file, @"shaders"]]]) [packs addObject:file];
    _packs = packs;
    // Crystall Metal draws shader packs itself; with every other renderer Iris does
    BOOL draws = [[PLProfiles resolveKeyForCurrentProfile:@"renderer"] isEqual:@ RENDERER_NAME_METAL];
    for (NSString *file in [fm contentsOfDirectoryAtPath:[gameDir stringByAppendingPathComponent:@"mods"] error:nil])
        draws |= [file.lowercaseString hasPrefix:@"iris"] && [file.lowercaseString hasSuffix:@".jar"];
    if (!packs.count) _packProblem = Say(@"no_packs");
    else if (!draws) _packProblem = Say(@"no_shaders");

    _chosen = [NSMutableSet setWithObjects:@"fast", @"balanced", @"beautiful", nil];
    if (!_packProblem) [_chosen addObjectsFromArray:[packs subarrayWithRange:NSMakeRange(0, MIN(packs.count, 4))]];
}

+ (NSDictionary *)state {
    CrystallBenchmark *page = [[self alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [page readOnly:YES];
    NSMutableArray *settings = [NSMutableArray new], *packs = [NSMutableArray new];
    for (NSDictionary *one in page->_settings) [settings addObject:@{@"id": one[@"id"], @"name": one[@"name"]}];
    if (!page->_packProblem) for (NSString *pack in page->_packs) if (packs.count < MostPacks) [packs addObject:@{@"id": [@"pack:" stringByAppendingString:pack], @"name": [page nameOf:pack]}];
    NSMutableDictionary *state = [@{@"profile": Text(PLProfiles.current.selectedProfile[@"name"]).length ? PLProfiles.current.selectedProfile[@"name"] : @"Minecraft",
        @"settings": settings, @"packs": packs} mutableCopy];
    state[@"problem"] = page->_problem;
    state[@"packProblem"] = page->_packProblem;
    state[@"report"] = page->_report;
    state[@"device"] = page->_device;
    return state;
}

+ (NSString *)start:(NSArray *)tests length:(NSInteger)length {
    CrystallBenchmark *page = [[self alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [page readOnly:NO];
    if (page->_problem) return page->_problem;
    page->_length = MIN(MAX(length, 0), 2);
    [page->_chosen removeAllObjects];
    if ([tests isKindOfClass:NSArray.class]) for (id one in tests) if ([one isKindOfClass:NSString.class]) [page->_chosen addObject:[one hasPrefix:@"pack:"] ? [one substringFromIndex:5] : one];
    NSString *profile = [page writePlan];
    if (!profile || ![CrystallShortcuts handleURL:[NSURL URLWithString:[CrystallShortcuts playLinkFor:profile world:nil]]]) return @"The benchmark could not be started.";
    return nil;
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSArray<NSDictionary *> *)results { return _report[@"results"]; }

- (int)seconds { return ((int[]) {12, 20, 40})[_length]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return Parts; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case PartResults: return self.results.count + ([self stoppedAt] ? 1 : 0);
        case PartSettings: return _settings.count;
        case PartShaders: return MAX(_packs.count, 1);
        default: return 1;
    }
}

- (NSString *)stoppedAt { return Text(_report[@"running"]).length ? _report[@"running"] : nil; }

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section == PartSettings) return Say(@"settings");
    if (section == PartShaders) return Say(@"shaders");
    if (section == PartLength) return Say(@"length");
    if (section != PartResults || ![self tableView:table numberOfRowsInSection:section]) return nil;
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:Number(_report[@"date"]) / 1000];
    return [NSString stringWithFormat:Say(@"last"), [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == PartResults && [self tableView:table numberOfRowsInSection:section]) {
        BOOL hot = NO;
        double limit = 0;
        for (NSDictionary *one in self.results) {
            if (![one isKindOfClass:NSDictionary.class]) continue;
            hot |= Number(one[@"heat"]) >= 2;
            if (Number(one[@"fps"]) > Number(one[@"limit"])) limit = Number(one[@"limit"]);
        }
        NSMutableArray *notes = [NSMutableArray arrayWithObject:Say(@"last.note")];
        if (limit > 0) [notes addObject:[NSString stringWithFormat:Say(@"screen"), lround(limit)]];
        if (_device) [notes addObject:[NSString stringWithFormat:Say(@"device"), Text(_device[@"renderer"]), (int)Number(_device[@"distance"]), (int)Number(_device[@"resolution"]), (int)Number(_device[@"width"]), (int)Number(_device[@"height"])]];
        if (Number(_device[@"world"]) > 0) [notes addObject:[NSString stringWithFormat:Say(@"world"), (int)Number(_device[@"world"])]];
        if (hot) [notes addObject:Say(@"hot")];
        return [notes componentsJoinedByString:@"\n"];
    }
    if (section == PartSettings) return Say(@"settings.note");
    if (section == PartShaders) return _packProblem ?: Say(@"shaders.note");
    if (section == PartStart) return _problem ?: [NSString stringWithFormat:@"%@ %@", [NSString stringWithFormat:Say(@"takes"), [self minutes]], Say(@"note")];
    return nil;
}

// The world, and for each test loading and flying
- (int)minutes { return (int)ceil((70 + ([self tests].count) * ([self seconds] + 12)) / 60.0); }

- (NSArray<NSDictionary *> *)tests {
    NSMutableArray *tests = [NSMutableArray arrayWithObject:@{@"id": @"own", @"name": Say(@"own")}];
    for (NSDictionary *one in _settings) {
        if (![_chosen containsObject:one[@"id"]]) continue;
        NSMutableDictionary *test = [one mutableCopy];
        test[@"pack"] = @"";
        [tests addObject:test];
    }
    if (!_packProblem) for (NSString *pack in _packs)
        if ([_chosen containsObject:pack]) [tests addObject:@{@"id": [@"pack:" stringByAppendingString:pack], @"name": [self nameOf:pack], @"pack": pack}];
    return tests;
}

- (NSString *)nameOf:(NSString *)pack {
    return [pack.pathExtension.lowercaseString isEqualToString:@"zip"] ? pack.stringByDeletingPathExtension : pack;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)at {
    BOOL results = at.section == PartResults;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:results ? UITableViewCellStyleValue1 : at.section == PartSettings ? UITableViewCellStyleSubtitle : UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (results) {
        [self fill:cell withResult:at.row];
    } else if (at.section == PartSettings) {
        NSDictionary *one = _settings[at.row];
        cell.textLabel.text = one[@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:Say([one[@"fancy"] boolValue] ? @"fancy" : @"plain"), [one[@"view"] intValue]];
        [self tick:cell on:[_chosen containsObject:one[@"id"]]];
    } else if (at.section == PartShaders) {
        cell.textLabel.text = _packs.count ? [self nameOf:_packs[at.row]] : Say(@"none");
        if (_packProblem) cell.textLabel.textColor = UIColor.secondaryLabelColor;
        else [self tick:cell on:[_chosen containsObject:_packs[at.row]]];
    } else if (at.section == PartLength) {
        UISegmentedControl *choice = [[UISegmentedControl alloc] initWithItems:@[Say(@"short"), Say(@"normal"), Say(@"long")]];
        choice.selectedSegmentIndex = _length;
        [choice addTarget:self action:@selector(length:) forControlEvents:UIControlEventValueChanged];
        choice.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:choice];
        [NSLayoutConstraint activateConstraints:@[
            [choice.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],
            [choice.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor],
            [choice.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],
            [choice.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8],
        ]];
    } else {
        cell.textLabel.text = Say(@"start");
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        cell.textLabel.textColor = _problem ? UIColor.tertiaryLabelColor : self.view.tintColor;
        cell.userInteractionEnabled = !_problem;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessibilityTraits |= UIAccessibilityTraitButton;
    }
    return cell;
}

- (void)tick:(UITableViewCell *)cell on:(BOOL)on {
    cell.imageView.image = [UIImage systemImageNamed:on ? @"checkmark.circle.fill" : @"circle"];
    cell.imageView.tintColor = on ? self.view.tintColor : UIColor.tertiaryLabelColor;
    cell.accessibilityTraits = on ? cell.accessibilityTraits | UIAccessibilityTraitSelected : cell.accessibilityTraits & ~UIAccessibilityTraitSelected;
}

- (void)fill:(UITableViewCell *)cell withResult:(NSInteger)row {
    if (row >= (NSInteger)self.results.count) {
        NSString *at = [self stoppedAt];
        cell.textLabel.text = [at hasPrefix:@"pack:"] ? [self nameOf:[at substringFromIndex:5]] : [at isEqualToString:@"prepare"] ? Say(@"title") : Say(at);
        cell.detailTextLabel.text = Say(@"closed");
        cell.imageView.image = [UIImage systemImageNamed:@"xmark.octagon.fill"];
        cell.imageView.tintColor = UIColor.systemRedColor;
        return;
    }
    NSDictionary *one = self.results[row];
    if (![one isKindOfClass:NSDictionary.class]) return;
    double fps = Number(one[@"fps"]), low = Number(one[@"low"]);
    BOOL taken = [Text(_report[@"taken"]) isEqualToString:Text(one[@"id"])];
    cell.textLabel.text = Text(one[@"name"]);
    cell.detailTextLabel.text = [NSString stringWithFormat:Say(@"fps"), lround(fps), lround(low)];
    cell.detailTextLabel.font = [UIFont monospacedDigitSystemFontOfSize:cell.detailTextLabel.font.pointSize weight:UIFontWeightRegular];
    cell.imageView.image = [UIImage systemImageNamed:taken ? @"checkmark.circle.fill" : fps >= 50 ? @"gauge.high" : fps >= 30 ? @"gauge.medium" : @"gauge.low"]
        ?: [UIImage systemImageNamed:@"speedometer"];
    cell.imageView.tintColor = fps >= 50 ? UIColor.systemGreenColor : fps >= 30 ? UIColor.systemOrangeColor : UIColor.systemRedColor;
}

- (void)length:(UISegmentedControl *)choice {
    _length = choice.selectedSegmentIndex;
    [self updateTime];
}

- (void)updateTime { [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:PartStart] withRowAnimation:UITableViewRowAnimationNone]; }

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)at {
    [table deselectRowAtIndexPath:at animated:YES];
    NSString *what = at.section == PartSettings ? _settings[at.row][@"id"] : at.section == PartShaders && !_packProblem ? _packs[at.row] : nil;
    if (what) {
        if ([_chosen containsObject:what]) [_chosen removeObject:what];
        else {
            NSUInteger packs = 0;
            for (NSString *pack in _packs) packs += [_chosen containsObject:pack];
            if (at.section == PartShaders && packs >= MostPacks) return;
            [_chosen addObject:what];
        }
        [self tick:[table cellForRowAtIndexPath:at] on:[_chosen containsObject:what]];
        [self updateTime];
    } else if (at.section == PartStart && !_problem) {
        [self start];
    }
}

// The profile to start, or nil
- (NSString *)writePlan {
    NSString *folder = Folder([CrystallQuickInstall gameFolder]);
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *words = [NSMutableDictionary new];
    for (NSString *key in @[@"title", @"prepare", @"use", @"keep", @"hint"]) words[key] = Say(key);
    NSData *plan = [NSJSONSerialization dataWithJSONObject:@{@"seconds": @([self seconds]), @"tests": [self tests], @"words": words} options:0 error:nil];
    NSString *profile = PLProfiles.current.selectedProfileName;
    if (!profile || ![plan writeToFile:[folder stringByAppendingPathComponent:@"plan.json"] atomically:YES]) return nil;
    [Text([CrystallQuickInstall targetOfSelectedProfile][@"mc"]) writeToFile:[folder stringByAppendingPathComponent:@"asked"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return profile;
}

- (void)start {
    NSString *profile = [self writePlan];
    if (!profile) return;
    [self dismissViewControllerAnimated:YES completion:^{
        [CrystallShortcuts handleURL:[NSURL URLWithString:[CrystallShortcuts playLinkFor:profile world:nil]]];
    }];
}

@end
