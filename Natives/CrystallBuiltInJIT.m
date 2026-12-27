#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UserNotifications/UserNotifications.h>
#import <Security/Security.h>
#include <dlfcn.h>
#import "CrystallBuiltInJIT.h"
#import "LauncherPreferences.h"
#import "utils.h"

// Foundation's NSExtension (not public on iOS): starts Crystall's own helper extension and gets its
// answer back. The helper is a share extension nobody sees (its activation rule is FALSEPREDICATE).
@protocol CBJExtensionClass <NSObject>
+ (id)extensionWithIdentifier:(NSString *)identifier error:(NSError **)error;
@end
@protocol CBJExtension <NSObject>
- (void)beginExtensionRequestWithInputItems:(NSArray *)inputItems completion:(void (^)(NSUUID *requestIdentifier))completion;
- (void)setRequestCompletionBlock:(void (^)(NSUUID *requestIdentifier, NSArray *extensionItems))block;
- (void)setRequestCancellationBlock:(void (^)(NSUUID *requestIdentifier, NSError *error))block;
- (void)setRequestInterruptionBlock:(void (^)(NSUUID *requestIdentifier))block;
@end

static NSString *const CBJItemType = @"com.crystall.jit.request";

// Requests the helper has not answered yet. With TXM a request only ends once its script lets go of Crystall
// (a game's script when Java starts, for example): a new one sent before then finds the debugger still busy.
static NSMutableSet *CBJRunning;
static NSUInteger CBJRunningCount(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ CBJRunning = [NSMutableSet new]; });
    @synchronized (CBJRunning) { return CBJRunning.count; }
}

// The pairing step lives in Frameworks/CrystallPairing.framework (see Natives/jithelper/CrystallPairing.m)
typedef NSData *(*CBJPairingRun)(NSString *name, void (^ready)(void), void (^pin)(NSString *code),
                                 BOOL (^cancelled)(void), NSString **errorText);

@interface CBJFlag : NSObject
@property(atomic) BOOL set;
@end
@implementation CBJFlag
@end

@interface CBJPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property(nonatomic, weak) UIViewController *screen;
@end

@interface CrystallBuiltInJIT ()
+ (void)show:(NSString *)title message:(NSString *)message on:(UIViewController *)screen;
+ (BOOL)savePairingData:(NSData *)data error:(NSString **)errorText;
@end

@implementation CrystallBuiltInJIT

#pragma mark Where things are

+ (NSString *)helperPath {
    return [NSBundle.mainBundle.builtInPlugInsPath stringByAppendingPathComponent:@"CrystallJITHelper.appex"];
}

+ (NSString *)helperIdentifier {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[self.helperPath stringByAppendingPathComponent:@"Info.plist"]];
    // SideStore gives the helper its own identifier when it installs Crystall: read the installed one
    return [info[@"CFBundleIdentifier"] isKindOfClass:NSString.class] ? info[@"CFBundleIdentifier"] : nil;
}

+ (NSString *)pairingFilePath {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:@"StikJIT/pairingFile.plist"];
}

+ (BOOL)helperInstalled {
    if (@available(iOS 17.4, *)) {
        // Inside LiveContainer Crystall's extensions are not Crystall's own
        if (getenv("LC_HOME_PATH")) return NO;
        return NSClassFromString(@"NSExtension") && self.helperIdentifier.length > 0;
    }
    return NO;
}

+ (CBJPairingRun)pairingFunction {
    static CBJPairingRun run;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"CrystallPairing.framework/CrystallPairing"];
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) return;
        void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            NSLog(@"[BuiltInJIT] CrystallPairing could not be loaded: %s", dlerror());
            return;
        }
        run = (CBJPairingRun)dlsym(handle, "CrystallPairingRun");
    });
    return run;
}

+ (BOOL)pairingAvailable {
    if (@available(iOS 27.0, *)) {
        if (getenv("LC_HOME_PATH")) return NO;
        NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"CrystallPairing.framework/CrystallPairing"];
        return [NSFileManager.defaultManager fileExistsAtPath:path];
    }
    return NO;
}

// A copy of the pairing file in the Keychain: if the file in Documents goes missing, it comes back from there
+ (NSDictionary *)pairingKeychainQuery {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"com.crystall.jit.pairing",
             (__bridge id)kSecAttrAccount: @"pairingFile"};
}

+ (NSData *)keychainPairingData {
    NSMutableDictionary *query = self.pairingKeychainQuery.mutableCopy;
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess || !result) return nil;
    return (__bridge_transfer NSData *)result;
}

+ (void)keepPairingDataInKeychain:(NSData *)data {
    if (!data.length || [self.keychainPairingData isEqualToData:data]) return;
    SecItemDelete((__bridge CFDictionaryRef)self.pairingKeychainQuery);
    NSMutableDictionary *item = self.pairingKeychainQuery.mutableCopy;
    item[(__bridge id)kSecValueData] = data;
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) NSLog(@"[BuiltInJIT] The pairing file could not be kept in the Keychain (%d)", (int)status);
}

+ (BOOL)hasPairingFile {
    NSString *path = self.pairingFilePath;
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm fileExistsAtPath:path]) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ [self keepPairingDataInKeychain:[NSData dataWithContentsOfFile:path]]; });
        return YES;
    }
    NSData *kept = self.keychainPairingData;
    if (!kept.length) return NO;
    [fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    BOOL restored = [kept writeToFile:path atomically:YES];
    NSLog(@"[BuiltInJIT] The pairing file was missing; %@ from the Keychain", restored ? @"restored it" : @"could not restore it");
    return restored;
}

+ (NSString *)noJITJavaHome {
    if (![getPrefObject(@"debug.jit_method") isEqual:@"nojit"]) return nil;
    NSString *home = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"java_runtimes/java-21-openjdk"];
    return [NSFileManager.defaultManager fileExistsAtPath:[home stringByAppendingPathComponent:@"lib/zero/libjvm.dylib"]] ? home : nil;
}

+ (BOOL)shouldUse {
    // "stikdebug": the user wants StikDebug (for example for Crystall inside LiveContainer)
    return ![getPrefObject(@"debug.jit_method") isEqual:@"stikdebug"] && self.helperInstalled && self.hasPairingFile;
}

+ (NSURL *)stikDebugURL {
    NSString *script = @"";
    if (DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
        NSData *data = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]];
        script = [@"&script-data=" stringByAppendingString:[data base64EncodedStringWithOptions:0] ?: @""];
    }
    return [NSURL URLWithString:[NSString stringWithFormat:@"stikjit://enable-jit?bundle-id=%@&pid=%d%@", NSBundle.mainBundle.bundleIdentifier, getpid(), script]];
}

#pragma mark Talking to the helper

// completion(ok, message, log) runs once, on the main queue
+ (void)runRequest:(NSDictionary *)request completion:(void (^)(BOOL ok, NSString *message, NSString *log))completion {
    __block BOOL answered = NO;
    void (^reply)(BOOL, NSString *, NSString *) = ^(BOOL ok, NSString *message, NSString *log) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (answered) return;
            answered = YES;
            if (log.length) NSLog(@"[BuiltInJIT] %@: %@\n%@", request[@"op"], message, log);
            completion(ok, message ?: @"", log ?: @"");
        });
    };

    NSString *identifier = self.helperIdentifier;
    Class extensionClass = NSClassFromString(@"NSExtension");
    if (!identifier || !extensionClass) {
        reply(NO, localize(@"crystall.jit.builtin.missing", nil), nil);
        return;
    }
    NSError *error = nil;
    id<CBJExtension> extension = [(Class<CBJExtensionClass>)extensionClass extensionWithIdentifier:identifier error:&error];
    if (!extension) {
        reply(NO, [NSString stringWithFormat:@"%@ (%@)", localize(@"crystall.jit.builtin.missing", nil), error.localizedDescription ?: identifier], nil);
        return;
    }

    // The helper answers with one item holding a plist: ok, message, log
    CBJRunningCount();
    @synchronized (CBJRunning) { [CBJRunning addObject:extension]; }
    void (^done)(void) = ^{ @synchronized (CBJRunning) { [CBJRunning removeObject:extension]; } };

    [extension setRequestCompletionBlock:^(NSUUID *requestIdentifier, NSArray *items) {
        NSExtensionItem *item = [items.firstObject isKindOfClass:NSExtensionItem.class] ? items.firstObject : nil;
        NSItemProvider *provider = item.attachments.firstObject;
        if (!provider) {
            reply(NO, localize(@"crystall.jit.builtin.no_answer", nil), nil);
            done();
            return;
        }
        [provider loadDataRepresentationForTypeIdentifier:CBJItemType completionHandler:^(NSData *data, NSError *loadError) {
            NSDictionary *result = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
            if (![result isKindOfClass:NSDictionary.class]) {
                reply(NO, loadError.localizedDescription ?: localize(@"crystall.jit.builtin.no_answer", nil), nil);
            } else {
                reply([result[@"ok"] boolValue], result[@"message"], result[@"log"]);
            }
            done();
        }];
    }];
    [extension setRequestCancellationBlock:^(NSUUID *requestIdentifier, NSError *cancelError) {
        reply(NO, cancelError.localizedDescription ?: localize(@"crystall.jit.builtin.no_answer", nil), nil);
        done();
    }];
    [extension setRequestInterruptionBlock:^(NSUUID *requestIdentifier) {
        reply(NO, localize(@"crystall.jit.builtin.stopped", nil), nil);
        done();
    }];

    NSData *payload = [NSPropertyListSerialization dataWithPropertyList:request format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    NSItemProvider *provider = [NSItemProvider new];
    [provider registerDataRepresentationForTypeIdentifier:CBJItemType visibility:NSItemProviderRepresentationVisibilityAll
        loadHandler:^NSProgress *(void (^load)(NSData *, NSError *)) {
            load(payload, nil);
            return nil;
        }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.attachments = @[provider];
    [extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *requestIdentifier) {
        if (!requestIdentifier) {
            reply(NO, localize(@"crystall.jit.builtin.missing", nil), nil);
            done();
        }
    }];
}

+ (NSMutableDictionary *)requestFor:(NSString *)op {
    NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:op forKey:@"op"];
    NSData *pairing = self.hasPairingFile ? [NSData dataWithContentsOfFile:self.pairingFilePath] : nil;
    if (!pairing) pairing = self.keychainPairingData;
    if (pairing) request[@"pairing"] = pairing;
    request[@"txm"] = @(DeviceHasJITFlags(JIT_FLAG_HAS_TXM));
    return request;
}

+ (void)enableJITOrElse:(void (^)(NSString *reason))failed {
    // The same script Crystall sends StikDebug: needed on iOS 26 devices with TXM
    NSData *script = nil;
    if (DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
        script = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]] ?: [NSData data];
    }
    [self enableJITWithScript:script orElse:failed];
}

+ (void)enableJITWithScript:(NSData *)script orElse:(void (^)(NSString *reason))failed {
    NSMutableDictionary *request = [self requestFor:@"enable"];
    request[@"pid"] = @(getpid());
    if (script) {
        request[@"script"] = [script base64EncodedStringWithOptions:0] ?: @"";
        request[@"force"] = @YES;
    }

    __block BOOL settled = NO;
    void (^fail)(NSString *) = ^(NSString *reason) {
        if (settled || isJITEnabled(false)) return;
        settled = YES;
        failed(reason);
    };
    // Once JIT is on, this request has done its job: the script may end later (Java detaches after its first request
    // when it can, iOS may stop the helper), and JIT being off then is no reason to open StikDebug.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (int i = 0; i < 1200 && !settled; i++) {
            if (isJITEnabled(false)) {
                dispatch_async(dispatch_get_main_queue(), ^{ settled = YES; });
                return;
            }
            usleep(100 * 1000);
        }
    });
    // The helper's connection (LocalDevVPN's tunnel, the debug service) often fails once and works a moment later, or a
    // helper that just ended is still letting go: try five times, three seconds apart, before StikDebug.
    __block void (^attempt)(int);
    attempt = ^(int tries) {
        [self runRequest:request completion:^(BOOL ok, NSString *message, NSString *log) {
            // With TXM the helper only answers once its script ends, long after JIT works
            if (ok) { settled = YES; return; }
            NSString *last = [[log componentsSeparatedByString:@"\n"] lastObject];
            NSString *reason = last.length && ![message containsString:last] ? [NSString stringWithFormat:@"%@\n%@", message, last] : message;
            NSLog(@"[BuiltInJIT] Try %d of 5 did not work: %@", tries, reason);
            if (settled || isJITEnabled(false)) return;
            if (tries < 5) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    if (!settled && !isJITEnabled(false) && attempt) attempt(tries + 1);
                });
                return;
            }
            fail(reason);
        }];
    };
    // A game's request that is still ending (its script letting go) first: up to 20 seconds
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        for (int i = 0; i < 40 && CBJRunningCount() > 0 && !settled; i++) usleep(500 * 1000);
        if (CBJRunningCount() > 0) NSLog(@"[BuiltInJIT] An earlier request is still running; asking anyway");
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!settled && !isJITEnabled(false) && attempt) attempt(1);
        });
    });
    // The block refers to itself; this ends that once the two minutes are over
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 125 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ attempt = nil; });
    // Downloading the Developer Disk Image the first time takes a while; nothing in two minutes is too long
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        fail(localize(@"crystall.jit.builtin.timeout", nil));
    });
}

#pragma mark Settings

+ (void)show:(NSString *)title message:(NSString *)message on:(UIViewController *)screen {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *top = screen;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    [top presentViewController:alert animated:YES completion:nil];
}

+ (BOOL)savePairingData:(NSData *)data error:(NSString **)errorText {
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
    if (![plist isKindOfClass:NSDictionary.class]) {
        if (errorText) *errorText = localize(@"crystall.jit.pairing.invalid", nil);
        return NO;
    }
    NSString *path = self.pairingFilePath;
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *error = nil;
    if (![data writeToFile:path options:NSDataWritingAtomic error:&error]) {
        if (errorText) *errorText = error.localizedDescription;
        return NO;
    }
    [self keepPairingDataInKeychain:data];
    return YES;
}

+ (void)importPairingFileFrom:(UIViewController *)screen {
    static CBJPickerDelegate *delegate;
    delegate = [CBJPickerDelegate new];
    delegate.screen = screen;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate = delegate;
    picker.allowsMultipleSelection = NO;
    [screen presentViewController:picker animated:YES completion:nil];
}

+ (void)pairThisDeviceFrom:(UIViewController *)screen {
    CBJPairingRun run = self.pairingFunction;
    if (!run) {
        [self show:localize(@"crystall.jit.pairing.title", nil) message:localize(@"crystall.jit.pairing.unavailable", nil) on:screen];
        return;
    }
    // The code also comes as a notification, so it can be read over Settings
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
        completionHandler:^(BOOL granted, NSError *error) {}];

    CBJFlag *cancelled = [CBJFlag new];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.jit.pairing.title", nil)
        message:localize(@"crystall.jit.pairing.starting", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        cancelled.set = YES;
    }]];
    [screen presentViewController:alert animated:YES completion:nil];

    // Keeps Crystall running for a while when Settings is opened
    __block UIBackgroundTaskIdentifier task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"Crystall pairing" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *errorText = nil;
        NSData *data = run(@"Crystall", ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                alert.message = localize(@"crystall.jit.pairing.instructions", nil);
            });
        }, ^(NSString *code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                alert.message = [NSString stringWithFormat:localize(@"crystall.jit.pairing.code", nil), code];
                UNMutableNotificationContent *content = [UNMutableNotificationContent new];
                content.title = localize(@"crystall.jit.pairing.title", nil);
                content.body = [NSString stringWithFormat:localize(@"crystall.jit.pairing.code_short", nil), code];
                content.sound = UNNotificationSound.defaultSound;
                [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:
                    [UNNotificationRequest requestWithIdentifier:@"crystall.pairing" content:content trigger:nil] withCompletionHandler:nil];
            });
        }, ^BOOL{
            return cancelled.set;
        }, &errorText);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (task != UIBackgroundTaskInvalid) {
                [UIApplication.sharedApplication endBackgroundTask:task];
                task = UIBackgroundTaskInvalid;
            }
            [UNUserNotificationCenter.currentNotificationCenter removeDeliveredNotificationsWithIdentifiers:@[@"crystall.pairing"]];
            void (^report)(void) = ^{
                if (cancelled.set) return;
                NSString *saveError = nil;
                if (data && [self savePairingData:data error:&saveError]) {
                    [self show:localize(@"crystall.jit.pairing.title", nil) message:localize(@"crystall.jit.pairing.done", nil) on:screen];
                } else {
                    [self show:localize(@"crystall.jit.pairing.failed", nil) message:saveError ?: errorText on:screen];
                }
            };
            if (alert.presentingViewController) {
                [alert dismissViewControllerAnimated:YES completion:report];
            } else {
                report();
            }
        });
    });
}

+ (void)runSettingsOp:(NSString *)op title:(NSString *)title from:(UIViewController *)screen {
    if (!self.helperInstalled) {
        [self show:title message:localize(@"crystall.jit.builtin.missing", nil) on:screen];
        return;
    }
    if (![op isEqualToString:@"reset"] && !self.hasPairingFile) {
        [self show:title message:localize(@"crystall.jit.builtin.no_pairing", nil) on:screen];
        return;
    }
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:title message:localize(@"crystall.jit.builtin.working", nil) preferredStyle:UIAlertControllerStyleAlert];
    [screen presentViewController:wait animated:YES completion:nil];
    [self runRequest:[self requestFor:op] completion:^(BOOL ok, NSString *message, NSString *log) {
        NSString *text = message;
        if (!ok && log.length) {
            NSArray *lines = [log componentsSeparatedByString:@"\n"];
            text = [NSString stringWithFormat:@"%@\n\n%@", message,
                [[lines subarrayWithRange:NSMakeRange(MAX(0, (NSInteger)lines.count - 4), MIN(lines.count, 4))] componentsJoinedByString:@"\n"]];
        }
        [wait dismissViewControllerAnimated:YES completion:^{
            [self show:title message:text on:screen];
        }];
    }];
}

+ (void)checkFrom:(UIViewController *)screen {
    [self runSettingsOp:@"prepare" title:localize(@"preference.title.builtin_jit_check", nil) from:screen];
}

+ (void)resetDiskImageFrom:(UIViewController *)screen {
    [self runSettingsOp:@"reset" title:localize(@"preference.title.builtin_jit_reset", nil) from:screen];
}

@end

@implementation CBJPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    NSString *errorText = nil;
    UIViewController *screen = self.screen;
    if (!screen) return;
    if ([CrystallBuiltInJIT savePairingData:data error:&errorText]) {
        [CrystallBuiltInJIT show:localize(@"preference.title.builtin_jit_import", nil) message:localize(@"crystall.jit.pairing.imported", nil) on:screen];
    } else {
        [CrystallBuiltInJIT show:localize(@"preference.title.builtin_jit_import", nil) message:errorText on:screen];
    }
}

@end
