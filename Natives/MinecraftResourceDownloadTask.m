#include <CommonCrypto/CommonDigest.h>
#include <sys/stat.h>

#import "authenticator/BaseAuthenticator.h"
#import "installer/modpack/ModpackAPI.h"
#import "AFNetworking.h"
#import "LauncherNavigationController.h"
#import "LauncherPreferences.h"
#import "MinecraftResourceDownloadTask.h"
#import "MinecraftResourceUtils.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

@interface MinecraftResourceDownloadTask ()
@property AFURLSessionManager* manager;
// Files that already passed SHA1 verification, keyed by path relative to GAME_DIR,
// valued by "sha|size|mtime". Lets us skip re-hashing unchanged files on every launch.
@property NSMutableDictionary<NSString *, NSString *> *verifiedCache;
@property NSString *verifiedCachePath;
@property BOOL verifiedCacheDirty;
- (BOOL)isMinecraftClientJarPath:(NSString *)path;
@end

@implementation MinecraftResourceDownloadTask

- (instancetype)init {
    self = [super init];
    // TODO: implement background download
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.timeoutIntervalForRequest = 86400;
    // Assets are thousands of small files from one host; the default (6) leaves bandwidth unused
    configuration.HTTPMaximumConnectionsPerHost = 12;
    //backgroundSessionConfigurationWithIdentifier:@"net.kdt.pojavlauncher.downloadtask"];
    self.manager = [[AFURLSessionManager alloc] initWithSessionConfiguration:configuration];
    self.fileList = [NSMutableArray new];
    self.progressList = [NSMutableArray new];
    return self;
}

- (void)dealloc {
    [self saveVerifiedCache];
}

// Add file to the queue
- (NSURLSessionDownloadTask *)createDownloadTask:(NSString *)url size:(NSUInteger)size sha:(NSString *)sha altName:(NSString *)altName toPath:(NSString *)path success:(void (^)())success {
    return [self createDownloadTask:url size:size sha:sha altName:altName toPath:path alreadyValid:[self checkSHA:sha forFile:path altName:altName] success:success];
}

// Same as above, for callers that already verified the file (e.g. the parallel pre-pass)
- (NSURLSessionDownloadTask *)createDownloadTask:(NSString *)url size:(NSUInteger)size sha:(NSString *)sha altName:(NSString *)altName toPath:(NSString *)path alreadyValid:(BOOL)valid success:(void (^)())success {
    if (valid) {
        if (success) success();
        return nil;
    } else if ([self isMinecraftClientJarPath:path] && ![self checkAccessWithDialog:YES]) {
        // Local accounts may download public metadata, libraries, and assets.
        // Keep the ownership check for the actual Minecraft client JAR.
        return nil;
    }

    NSString *name = altName ?: path.lastPathComponent;
    NSURLRequest *request = [NSURLRequest requestWithURL:[NSURL URLWithString:url]];
    __block NSProgress *progress;
    __block NSURLSessionDownloadTask *task = [self.manager downloadTaskWithRequest:request progress:nil
    destination:^NSURL * _Nonnull(NSURL * _Nonnull targetPath, NSURLResponse * _Nonnull response) {
        NSLog(@"[MCDL] Downloading %@", name);
        progress = [self.manager downloadProgressForTask:task];
        [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        return [NSURL fileURLWithPath:path];
    } completionHandler:^(NSURLResponse * _Nonnull response, NSURL * _Nullable filePath, NSError * _Nullable error) {
        if ([response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode >= 400) {
            // The server's error page was saved as the file. Without a checksum it would count as fine from now on
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
        }
        if (self.progress.cancelled) {
            // Ignore any further errors
        } else if (error != nil) {
            [self finishDownloadWithError:error file:name];
        } else if (![self checkSHA:sha forFile:path altName:altName]) {
            [self finishDownloadWithErrorString:[NSString stringWithFormat:@"Failed to verify file %@: SHA1 mismatch", path.lastPathComponent]];
        } else {
            progress.totalUnitCount = progress.completedUnitCount;
            if (success) success();
        }
    }];

    // Also when the size is not known: a file that is not counted could be left out, as if nothing were to download
    if (task) {
        [self addDownloadTaskToProgress:task size:size];
        [self.fileList addObject:name];
    }

    return task;
}

- (NSURLSessionDownloadTask *)createDownloadTask:(NSString *)url size:(NSUInteger)size sha:(NSString *)sha altName:(NSString *)altName toPath:(NSString *)path {
    return [self createDownloadTask:url size:size sha:sha altName:altName toPath:path success:nil];
}

- (void)addDownloadTaskToProgress:(NSURLSessionDownloadTask *)task size:(NSInteger)size {
    NSProgress *progress = [self.manager downloadProgressForTask:task];
    NSUInteger fileSize = size>0 ? size : 1;
    progress.kind = NSProgressKindFile;
    if (size > 0) {
        progress.totalUnitCount = fileSize;
    }
    [self.progressList addObject:progress];
    [self.progress addChild:progress withPendingUnitCount:fileSize];
    self.progress.totalUnitCount += fileSize;
    self.textProgress.totalUnitCount = self.progress.totalUnitCount;
}

- (void)downloadVersionMetadata:(NSDictionary *)version success:(void (^)())success {
    // Download base json
    NSString *versionStr = version[@"id"];
    if ([versionStr isEqualToString:@"latest-release"]) {
        versionStr = getPrefObject(@"internal.latest_version.release");
    } else if ([versionStr isEqualToString:@"latest-snapshot"]) {
        versionStr = getPrefObject(@"internal.latest_version.snapshot");
    }

    NSString *path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), versionStr];
    // Find it again to resolve latest-*
    version = (id)[MinecraftResourceUtils findVersion:versionStr inList:remoteVersionList];

    void(^completionBlock)(void) = ^{
        self.metadata = parseJSONFromFile(path);
        if (self.metadata[@"NSErrorObject"]) {
            [self finishDownloadWithErrorString:[self.metadata[@"NSErrorObject"] localizedDescription]];
            return;
        }
        if (self.metadata[@"inheritsFrom"]) {
            NSMutableDictionary *inheritsFromDict = parseJSONFromFile([NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), self.metadata[@"inheritsFrom"]]);
            if (inheritsFromDict) {
                [MinecraftResourceUtils processVersion:self.metadata inheritsFrom:inheritsFromDict];
                self.metadata = inheritsFromDict;
            }
        }
        [MinecraftResourceUtils tweakVersionJson:self.metadata];
        success();
    };

    if (!version) {
        // This is likely local version, check if json exists and has inheritsFrom
        NSMutableDictionary *json = parseJSONFromFile(path);
        if (json[@"NSErrorObject"]) {
            [self finishDownloadWithErrorString:[json[@"NSErrorObject"] localizedDescription]];
            return;
        } else if (json[@"inheritsFrom"]) {
            version = (id)[MinecraftResourceUtils findVersion:json[@"inheritsFrom"] inList:remoteVersionList];
            path = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), json[@"inheritsFrom"]];
        } else {
            completionBlock();
            return;
        }
    }

    versionStr = version[@"id"];
    NSString *url = version[@"url"];
    NSString *sha = url.stringByDeletingLastPathComponent.lastPathComponent;
    NSUInteger size = [version[@"size"] unsignedLongLongValue];

    NSURLSessionDownloadTask *task = [self createDownloadTask:url size:size sha:sha altName:nil toPath:path success:completionBlock];
    [task resume];
}

#pragma mark - Minecraft installation

- (void)downloadAssetMetadataWithSuccess:(void (^)())success {
    NSDictionary *assetIndex = self.metadata[@"assetIndex"];
    if (!assetIndex) {
        success();
        return;
    }
    NSString *name = [NSString stringWithFormat:@"assets/indexes/%@.json", assetIndex[@"id"]];
    NSString *path = [@(getenv("GAME_DIR")) stringByAppendingPathComponent:name];
    NSString *url = assetIndex[@"url"];
    NSString *sha = url.stringByDeletingLastPathComponent.lastPathComponent;
    NSUInteger size = [assetIndex[@"size"] unsignedLongLongValue];
    NSURLSessionDownloadTask *task = [self createDownloadTask:url size:size sha:sha altName:name toPath:path success:^{
        self.metadata[@"assetIndexObj"] = parseJSONFromFile(path);
        success();
    }];
    [task resume];
}

// Verifies every entry in parallel, then queues downloads (serially) for the ones that failed.
// Entry keys: url, size, sha, name, path
- (NSArray *)createTasksForEntries:(NSArray<NSDictionary *> *)entries {
    NSUInteger count = entries.count;
    BOOL checkSHA = getPrefBool(@"general.check_sha");
    BOOL *valid = calloc(MAX(count, 1), sizeof(BOOL));
    dispatch_apply(count, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
        @autoreleasepool {
            NSDictionary *entry = entries[i];
            valid[i] = [self verifyFile:entry[@"path"] sha:entry[@"sha"] altName:entry[@"name"] checkSHA:checkSHA];
        }
    });
    [self saveVerifiedCache];

    NSMutableArray *tasks = [NSMutableArray new];
    for (NSUInteger i = 0; i < count; i++) {
        NSDictionary *entry = entries[i];
        NSURLSessionDownloadTask *task = [self createDownloadTask:entry[@"url"] size:[entry[@"size"] unsignedLongLongValue] sha:entry[@"sha"] altName:entry[@"name"] toPath:entry[@"path"] alreadyValid:valid[i] success:nil];
        if (task) {
            [tasks addObject:task];
        } else if (self.progress.cancelled) {
            free(valid);
            return nil;
        }
    }
    free(valid);
    return tasks;
}

static NSDictionary *downloadEntry(NSString *url, NSUInteger size, NSString *sha, NSString *name, NSString *path) {
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithCapacity:5];
    entry[@"url"] = url;
    entry[@"size"] = @(size);
    entry[@"sha"] = sha;
    entry[@"name"] = name;
    entry[@"path"] = path;
    return entry;
}

- (NSArray *)downloadClientLibraries {
    NSMutableArray *entries = [NSMutableArray new];
    for (NSDictionary *library in self.metadata[@"libraries"]) {
        NSString *name = library[@"name"];

        NSMutableDictionary *artifact = library[@"downloads"][@"artifact"];
        if (artifact == nil && [name containsString:@":"]) {
            NSLog(@"[MCDL] Unknown artifact object for %@, attempting to generate one", name);
            artifact = [[NSMutableDictionary alloc] init];
            NSString *prefix = library[@"url"] == nil ? @"https://libraries.minecraft.net/" : [library[@"url"] stringByReplacingOccurrencesOfString:@"http://" withString:@"https://"];
            NSArray *libParts = [name componentsSeparatedByString:@":"];
            artifact[@"path"] = [NSString stringWithFormat:@"%1$@/%2$@/%3$@/%2$@-%3$@.jar", [libParts[0] stringByReplacingOccurrencesOfString:@"." withString:@"/"], libParts[1], libParts[2]];
            artifact[@"url"] = [NSString stringWithFormat:@"%@%@", prefix, artifact[@"path"]];
            artifact[@"sha1"] = library[@"checksums"][0];
            // Fabric's and Quilt's lists have these next to the name
            if (!artifact[@"sha1"] && [library[@"sha1"] isKindOfClass:NSString.class]) artifact[@"sha1"] = library[@"sha1"];
            if ([library[@"size"] isKindOfClass:NSNumber.class]) artifact[@"size"] = library[@"size"];
        }

        NSString *path = [NSString stringWithFormat:@"%s/libraries/%@", getenv("GAME_DIR"), artifact[@"path"]];
        NSString *sha = artifact[@"sha1"];
        NSUInteger size = [artifact[@"size"] unsignedLongLongValue];
        NSString *url = artifact[@"url"];
        if ([library[@"skip"] boolValue]) {
            NSLog(@"[MDCL] Skipped library %@", name);
            continue;
        }

        [entries addObject:downloadEntry(url, size, sha, name, path)];
    }
    return [self createTasksForEntries:entries];
}

- (NSArray *)downloadClientAssets {
    NSMutableArray *entries = [NSMutableArray new];
    NSDictionary *assets = self.metadata[@"assetIndexObj"];
    if (!assets) {
        return @[];
    }
    for (NSString *name in assets[@"objects"]) {
        NSDictionary *object = assets[@"objects"][name];
        NSString *hash = object[@"hash"];
        NSString *pathname = [NSString stringWithFormat:@"%@/%@", [hash substringToIndex:2], hash];
        NSUInteger size = [object[@"size"] unsignedLongLongValue];

        NSString *path;
        if ([assets[@"map_to_resources"] boolValue]) {
            path = [NSString stringWithFormat:@"%s/resources/%@", getenv("GAME_DIR"), name];
        } else {
            path = [NSString stringWithFormat:@"%s/assets/objects/%@", getenv("GAME_DIR"), pathname];
        }

        /* Special case for 1.19+
         * Since 1.19-pre1, setting the window icon on macOS invokes ObjC.
         * However, if an IOException occurs, it won't try to set.
         * We skip downloading the icon file to workaround this. */
        if ([name hasSuffix:@"/minecraft.icns"]) {
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            continue;
        }

        NSString *url = [NSString stringWithFormat:@"https://resources.download.minecraft.net/%@", pathname];
        [entries addObject:downloadEntry(url, size, hash, name, path)];
    }
    return [self createTasksForEntries:entries];
}

- (void)downloadVersion:(NSDictionary *)version {
    [self prepareForDownload];
    [self downloadVersionMetadata:version success:^{
        [self downloadAssetMetadataWithSuccess:^{
          // This block may run on the main queue (when the index had to be downloaded);
          // move file verification off it so the UI stays responsive.
          dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray *libTasks = [self downloadClientLibraries];
            if (!libTasks) return; // cancelled
            NSArray *assetTasks = [self downloadClientAssets];
            if (!assetTasks) return; // cancelled
            // Drop the 1 byte we set initially
            self.progress.totalUnitCount--;
            self.textProgress.totalUnitCount--;
            if (self.progress.totalUnitCount == 0) {
                // We have nothing to download, invoke completion observer
                self.progress.totalUnitCount = 1;
                self.progress.completedUnitCount = 1;
                self.textProgress.totalUnitCount = 1;
                self.textProgress.completedUnitCount = 1;
                return;
            }
            [libTasks makeObjectsPerformSelector:@selector(resume)];
            [assetTasks makeObjectsPerformSelector:@selector(resume)];
            [self.metadata removeObjectForKey:@"assetIndexObj"];
          });
        }];
    }];
}

#pragma mark - Modpack installation

- (void)downloadModpackFromAPI:(ModpackAPI *)api detail:(NSDictionary *)modDetail atIndex:(NSUInteger)selectedVersion {
    [self prepareForDownload];

    NSString *url = modDetail[@"versionUrls"][selectedVersion];
    NSUInteger size = [modDetail[@"versionSizes"][selectedVersion] unsignedLongLongValue];
    NSString *sha = modDetail[@"versionHashes"][selectedVersion];
    NSString *name = [[modDetail[@"title"] lowercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    name = [name stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    NSString *packagePath = [NSTemporaryDirectory() stringByAppendingFormat:@"/%@.zip", name];

    NSURLSessionDownloadTask *task = [self createDownloadTask:url size:size sha:sha altName:nil toPath:packagePath success:^{
        NSString *path = [NSString stringWithFormat:@"%s/custom_gamedir/%@", getenv("GAME_DIR"), name];
        [api downloader:self submitDownloadTasksFromPackage:packagePath toPath:path];
    }];
    [task resume];
}

#pragma mark - Utilities

- (void)prepareForDownload {
    // Create a fake progress which is used to update completedUnitCount properly
    // (completedUnitCount does not update unless subprogress completes)
    self.textProgress = [NSProgress new];
    self.textProgress.kind = NSProgressKindFile;
    self.textProgress.fileOperationKind = NSProgressFileOperationKindDownloading;
    self.textProgress.totalUnitCount = -1;

    self.progress = [NSProgress new];
    // Push 1 byte so it won't accidentally finish after downloading assets index
    self.progress.totalUnitCount = 1;
    [self.fileList removeAllObjects];
    [self.progressList removeAllObjects];
    [self loadVerifiedCache];
}

- (void)finishDownloadWithErrorString:(NSString *)error {
    [self.progress cancel];
    [self.manager invalidateSessionCancelingTasks:YES resetSession:YES];
    showDialog(localize(@"Error", nil), error);
    self.handleError();
}

- (void)finishDownloadWithError:(NSError *)error file:(NSString *)file {
    NSString *errorStr = [NSString stringWithFormat:localize(@"launcher.mcl.error_download", NULL), file, error.localizedDescription];
    NSLog(@"[MCDL] Error: %@ %@", errorStr, NSThread.callStackSymbols);
    [self finishDownloadWithErrorString:errorStr];
}
// The official client JAR is stored as versions/<version>/<version>.jar.
// Library artifacts can also be JARs, so identify the client by its path,
// not by its extension or download host.
- (BOOL)isMinecraftClientJarPath:(NSString *)path {
    if (![path isKindOfClass:NSString.class] || path.length == 0) {
        return NO;
    }

    NSString *normalizedPath = [path stringByStandardizingPath];
    NSString *versionDirectory = normalizedPath.stringByDeletingLastPathComponent;
    NSString *versionsDirectory = versionDirectory.stringByDeletingLastPathComponent;
    NSString *versionName = versionDirectory.lastPathComponent;
    NSString *expectedFileName = [versionName stringByAppendingString:@".jar"];

    return [versionsDirectory.lastPathComponent isEqualToString:@"versions"]
        && [normalizedPath.lastPathComponent isEqualToString:expectedFileName];
}

 // Check whether the account is authorized to download Minecraft files.
- (BOOL)checkAccessWithDialog:(BOOL)show {
    NSDictionary *authData = BaseAuthenticator.current.authData;

    NSString *username =
        [authData[@"username"] isKindOfClass:NSString.class]
        ? authData[@"username"] : @"";

    NSString *gamertag =
        [authData[@"xboxGamertag"] isKindOfClass:NSString.class]
        ? authData[@"xboxGamertag"] : @"";

    BOOL isDemo = [username hasPrefix:@"Demo."];
    BOOL hasXboxAccount = gamertag.length > 0;

    if (isDemo || hasXboxAccount) {
        return YES;
    }

    if (show) {
        [self finishDownloadWithErrorString:
         @"This account is not verified for Minecraft downloads. Please sign in with an account that has Minecraft access."];
    } else {
        [self.progress cancel];
    }

    return NO;
}

#pragma mark - File verification

static NSString *sha1OfFile(NSString *path) {
    // Memory-map instead of copying the whole file into RAM
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (data == nil) return nil;
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    char hex[CC_SHA1_DIGEST_LENGTH * 2 + 1];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
        snprintf(hex + i * 2, 3, "%02x", digest[i]);
    }
    return @(hex);
}

// Cache key: path relative to GAME_DIR, so it survives the app container moving on updates
- (NSString *)verifiedCacheKeyForPath:(NSString *)path {
    NSString *gameDir = [@(getenv("GAME_DIR")) stringByAppendingString:@"/"];
    return [path hasPrefix:gameDir] ? [path substringFromIndex:gameDir.length] : path;
}

- (void)loadVerifiedCache {
    @synchronized (self) {
        self.verifiedCachePath = [NSString stringWithFormat:@"%s/.verified_files.plist", getenv("GAME_DIR")];
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:self.verifiedCachePath];
        self.verifiedCache = [saved isKindOfClass:NSDictionary.class] ? saved.mutableCopy : [NSMutableDictionary new];
        self.verifiedCacheDirty = NO;
    }
}

- (void)saveVerifiedCache {
    @synchronized (self) {
        if (!self.verifiedCacheDirty || !self.verifiedCachePath) return;
        [self.verifiedCache writeToFile:self.verifiedCachePath atomically:YES];
        self.verifiedCacheDirty = NO;
    }
}

// Thread-safe (used from the parallel pre-pass): does not touch preferences.
- (BOOL)verifyFile:(NSString *)path sha:(NSString *)sha altName:(NSString *)altName checkSHA:(BOOL)checkSHA {
    struct stat st;
    if (path == nil || stat(path.fileSystemRepresentation, &st) != 0) {
        return NO;
    }
    if (!checkSHA) {
        return YES;
    }
    if (sha.length == 0) {
        // When sha = skip, only check for file existence
        NSLog(@"[MCDL] Warning: couldn't find SHA for %@, have to assume it's good.", path);
        return YES;
    }

    // If the file is unchanged since it last passed verification, don't hash it again
    NSString *key = [self verifiedCacheKeyForPath:path];
    NSString *fingerprint = [NSString stringWithFormat:@"%@|%lld|%ld.%09ld", sha,
        (long long)st.st_size, (long)st.st_mtimespec.tv_sec, (long)st.st_mtimespec.tv_nsec];
    @synchronized (self) {
        if ([self.verifiedCache[key] isEqualToString:fingerprint]) {
            return YES;
        }
    }

    NSString *localSHA = sha1OfFile(path);
    if (localSHA == nil) {
        NSLog(@"[MCDL] SHA1 checker: file doesn't exist: %@", altName ? altName : path.lastPathComponent);
        return NO;
    }
    BOOL check = [sha.lowercaseString isEqualToString:localSHA];
    if (check) {
        @synchronized (self) {
            self.verifiedCache[key] = fingerprint;
            self.verifiedCacheDirty = YES;
        }
    } else {
        NSLog(@"[MCDL] SHA1 failed for %@ (expected: %@, got: %@)",
            altName ? altName : path.lastPathComponent, sha, localSHA);
    }
    return check;
}

- (BOOL)checkSHA:(NSString *)sha forFile:(NSString *)path altName:(NSString *)altName {
    return [self verifyFile:path sha:sha altName:altName checkSHA:getPrefBool(@"general.check_sha")];
}

@end
