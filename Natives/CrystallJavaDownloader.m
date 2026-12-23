#import "CrystallJavaDownloader.h"
#import "CrystallBuiltInJIT.h"
#import "LauncherPreferences.h"
#import "LauncherPrefManageJREViewController.h"
#import "PLProfiles.h"
#import "UnzipKit.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

// The runtimes the app used to ship with, from the same place the build got them
static NSArray<NSNumber *> *JDVersions(void) {
    return @[@8, @17, @21, @25];
}

static NSURL *JDURL(int version) {
    return [NSURL URLWithString:[NSString stringWithFormat:@"https://assets.angelauramc.dev/openjdk/ios-arm64/jre%d-ios-aarch64.zip", version]];
}

static NSString *JDFolderName(int version) {
    return [NSString stringWithFormat:@"java-%d-openjdk", version];
}

static NSString *JDDownloadedPath(int version) {
    return [NSString stringWithFormat:@"%s/java_runtimes/%@", getenv("AME_HOME"), JDFolderName(version)];
}

@interface LauncherPrefManageJREViewController (CrystallExtract)
+ (NSString *)extractTarXZ:(NSString *)inPath to:(NSString *)outPath progress:(NSProgress *)progress fileProgress:(NSProgress *)fileProgress fileCallback:(void(^)(NSString* name))fileCallback;
@end

@interface CrystallJavaDownloader ()
+ (void)download:(int)version from:(UIViewController *)presenter done:(void (^)(BOOL ok))done;
@property(nonatomic) UIAlertController *alert;
@property(nonatomic) NSURLSessionDownloadTask *task;
@property(nonatomic) NSProgress *unpackProgress;
@property(nonatomic) NSTimer *timer;
@property(nonatomic) int version;
@property(nonatomic) BOOL cancelled;
@end

// Only one download at a time
static CrystallJavaDownloader *running;

@implementation CrystallJavaDownloader

+ (BOOL)isInstalled:(int)version {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *bundled = [NSString stringWithFormat:@"%@/java_runtimes/%@", NSBundle.mainBundle.bundlePath, JDFolderName(version)];
    if ([fm fileExistsAtPath:bundled]) return YES;
    NSString *downloaded = JDDownloadedPath(version);
    // An unpack that did not finish leaves its ".installing" marker
    return [fm fileExistsAtPath:[downloaded stringByAppendingPathComponent:@"release"]] &&
        ![fm fileExistsAtPath:[downloaded stringByAppendingPathComponent:@".installing"]];
}

// Points the launcher at a downloaded runtime
+ (void)registerDownloaded:(int)version {
    NSMutableDictionary *homes = [getPrefObject(@"java.java_homes") mutableCopy] ?: [NSMutableDictionary new];
    NSString *bundled = [NSString stringWithFormat:@"%@/java_runtimes/%@", NSBundle.mainBundle.bundlePath, JDFolderName(version)];
    if ([NSFileManager.defaultManager fileExistsAtPath:bundled]) return;
    homes[@(version).stringValue] = JDFolderName(version);
    setPrefObject(@"java.java_homes", homes);
}

#pragma mark - Before a game starts

+ (void)ensureJavaForMetadata:(NSDictionary *)metadata from:(UIViewController *)presenter ready:(void (^)(void))ready {
    // No JIT always runs the Java 21 inside the app (JavaLauncher says so if the version can't)
    if (!isJITEnabled(false) && CrystallBuiltInJIT.noJITJavaHome) {
        ready();
        return;
    }
    // The same choice the launcher makes (see SurfaceViewController and JavaLauncher)
    NSDictionary *javaVersion = [metadata[@"javaVersion"] isKindOfClass:NSDictionary.class] ? metadata[@"javaVersion"] : nil;
    int minVersion = [javaVersion[@"majorVersion"] intValue];
    if (minVersion == 0) minVersion = [javaVersion[@"version"] intValue];
    int preferred = [PLProfiles resolveKeyForCurrentProfile:@"javaVersion"].intValue;
    if (preferred > 0 && minVersion <= preferred) minVersion = preferred;
    NSString *tag = minVersion <= 8 ? @"1_16_5_older" : @"1_17_newer";

    if (getSelectedJavaHome(tag, minVersion)) {
        ready();
        return;
    }
    // A downloaded one may just not be in the settings yet
    int wanted = getSelectedJavaVersion(tag, minVersion).intValue;
    if (wanted == 0) {
        for (NSNumber *v in JDVersions()) {
            if (v.intValue >= minVersion) { wanted = v.intValue; break; }
        }
    }
    if (![JDVersions() containsObject:@(wanted)]) {
        ready(); // nothing known to download: the launcher explains what is missing
        return;
    }
    if ([self isInstalled:wanted]) {
        [self registerDownloaded:wanted];
        ready();
        return;
    }
    [self download:wanted from:presenter done:^(BOOL ok) {
        if (ok) ready();
    }];
}

#pragma mark - Downloading

+ (void)download:(int)version from:(UIViewController *)presenter done:(void (^)(BOOL ok))done {
    if (running) return;
    CrystallJavaDownloader *job = [CrystallJavaDownloader new];
    job.version = version;
    running = job;
    [job startFrom:presenter done:done];
}

- (void)startFrom:(UIViewController *)presenter done:(void (^)(BOOL ok))done {
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    self.alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:localize(@"crystall.java.downloading_title", nil), self.version]
        message:localize(@"crystall.java.starting", nil) preferredStyle:UIAlertControllerStyleAlert];
    __weak CrystallJavaDownloader *weakSelf = self;
    [self.alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        weakSelf.cancelled = YES;
        [weakSelf.task cancel];
        [weakSelf.unpackProgress cancel];
    }]];
    UIViewController *top = presenter;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:self.alert animated:YES completion:nil];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *timer) { [weakSelf updateText]; }];

    void (^finish)(NSString *error) = ^(NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.timer invalidate];
            UIApplication.sharedApplication.idleTimerDisabled = NO;
            BOOL ok = error == nil && !self.cancelled;
            if (ok) [CrystallJavaDownloader registerDownloaded:self.version];
            void (^closed)(void) = ^{
                if (error && !self.cancelled) {
                    showDialog(localize(@"crystall.java.failed_title", nil), [NSString stringWithFormat:localize(@"crystall.java.failed", nil), self.version, error]);
                }
                running = nil;
                if (done) done(ok);
            };
            // After Cancel it is gone already
            if (self.alert.presentingViewController) [self.alert dismissViewControllerAnimated:YES completion:closed];
            else closed();
        });
    };

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:JDURL(self.version)];
    request.timeoutInterval = 60;
    self.task = [NSURLSession.sharedSession downloadTaskWithRequest:request completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error || status != 200 || !location) {
            finish(error.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status]);
            return;
        }
        // The file is removed when this returns: unpack it right here, on this background queue
        finish([self unpack:location.path]);
    }];
    [self.task resume];
}

- (NSString *)unpack:(NSString *)zipPath {
    if (self.cancelled) return localize(@"crystall.java.cancelled", nil);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *temp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"java-%d-%@", self.version, NSUUID.UUID.UUIDString]];
    [fm createDirectoryAtPath:temp withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *(^cleanup)(NSString *) = ^NSString *(NSString *message) {
        [fm removeItemAtPath:temp error:nil];
        return message;
    };

    // The download is a zip with the runtime's .tar.xz inside
    NSError *error = nil;
    UZKArchive *archive = [[UZKArchive alloc] initWithPath:zipPath error:&error];
    NSString *xzName = nil;
    for (UZKFileInfo *info in archive ? [archive listFileInfo:&error] : @[]) {
        NSString *name = [info.filename stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        if ([name hasSuffix:@".tar.xz"] && ![name containsString:@".."]) { xzName = info.filename; break; }
    }
    if (!xzName) return cleanup(error.localizedDescription ?: localize(@"crystall.java.bad_download", nil));
    NSString *xzPath = [temp stringByAppendingPathComponent:@"runtime.tar.xz"];
    NSData *xz = [archive extractDataFromFile:xzName error:&error];
    if (!xz || ![xz writeToFile:xzPath atomically:NO]) return cleanup(error.localizedDescription ?: localize(@"crystall.java.bad_download", nil));
    xz = nil;
    if (self.cancelled) return cleanup(localize(@"crystall.java.cancelled", nil));

    NSString *outPath = JDDownloadedPath(self.version);
    [fm removeItemAtPath:outPath error:nil];
    [fm createDirectoryAtPath:outPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    unsigned long long size = [fm attributesOfItemAtPath:xzPath error:nil].fileSize;
    NSProgress *progress = [NSProgress progressWithTotalUnitCount:(int64_t)size];
    NSProgress *fileProgress = [NSProgress progressWithTotalUnitCount:0];
    self.unpackProgress = progress;
    NSString *message = [LauncherPrefManageJREViewController extractTarXZ:xzPath to:outPath progress:progress fileProgress:fileProgress fileCallback:^(NSString *name) {}];
    if (!message && progress.cancelled) message = localize(@"crystall.java.cancelled", nil);
    if (message) {
        [fm removeItemAtPath:outPath error:nil];
        return cleanup(message);
    }
    // The AWT bridge the build used to add to every runtime
    NSString *awt = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"libawt_xawt.dylib"];
    NSString *awtTarget = [outPath stringByAppendingPathComponent:@"lib/libawt_xawt.dylib"];
    if ([fm fileExistsAtPath:awt] && ![fm fileExistsAtPath:awtTarget]) {
        [fm copyItemAtPath:awt toPath:awtTarget error:nil];
    }
    NSLog(@"[JavaDownloader] Java %d is ready in %@", self.version, outPath);
    return cleanup(nil);
}

- (void)updateText {
    NSString *text;
    if (self.unpackProgress) {
        text = [NSString stringWithFormat:localize(@"crystall.java.unpacking", nil), (int)lround(self.unpackProgress.fractionCompleted * 100)];
    } else if (self.task.countOfBytesExpectedToReceive > 0) {
        NSString *got = [NSByteCountFormatter stringFromByteCount:self.task.countOfBytesReceived countStyle:NSByteCountFormatterCountStyleFile];
        NSString *all = [NSByteCountFormatter stringFromByteCount:self.task.countOfBytesExpectedToReceive countStyle:NSByteCountFormatterCountStyleFile];
        text = [NSString stringWithFormat:localize(@"crystall.java.progress", nil), got, all];
    } else {
        text = localize(@"crystall.java.starting", nil);
    }
    self.alert.message = [NSString stringWithFormat:@"%@\n\n%@", localize(@"crystall.java.once", nil), text];
}

@end

#pragma mark - Settings screen

@implementation CrystallJavaDownloadViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    self.title = localize(@"preference.title.download_java", nil);
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return JDVersions().count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return localize(@"crystall.java.menu_message", nil);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"java"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"java"];
    int version = JDVersions()[indexPath.row].intValue;
    BOOL installed = [CrystallJavaDownloader isInstalled:version];
    cell.textLabel.text = [NSString stringWithFormat:@"Java %d", version];
    cell.detailTextLabel.text = localize([NSString stringWithFormat:@"crystall.java.for_%d", version], nil);
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.imageView.image = [UIImage systemImageNamed:installed ? @"checkmark.circle.fill" : @"arrow.down.circle"];
    cell.imageView.tintColor = installed ? UIColor.systemGreenColor : nil;
    UILabel *state = [UILabel new];
    state.text = localize(installed ? @"crystall.java.state_installed" : @"crystall.java.state_get", nil);
    state.textColor = installed ? UIColor.secondaryLabelColor : self.view.tintColor;
    state.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [state sizeToFit];
    cell.accessoryView = state;
    cell.selectionStyle = installed ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    int version = JDVersions()[indexPath.row].intValue;
    if ([CrystallJavaDownloader isInstalled:version]) return;
    __weak CrystallJavaDownloadViewController *weakSelf = self;
    [CrystallJavaDownloader download:version from:self done:^(BOOL ok) {
        [weakSelf.tableView reloadData];
    }];
}

@end
