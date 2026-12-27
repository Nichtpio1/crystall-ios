#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <os/proc.h>
#import "CrystallMoreRAM.h"
#import "LauncherPreferences.h"
#import "utils.h"

// CrystallAccountBridge in CrystallAccount.framework (Natives/ramhelper/Sources/CrystallAccount)
@protocol CMRBridge <NSObject>
+ (NSString *)savedEmail;
+ (BOOL)hasSavedAccount;
+ (void)forgetAccount;
+ (NSDictionary *)importSideStoreAccount:(NSData *)data filePassword:(NSString *)filePassword;
+ (void)enableMoreMemoryForAppleID:(NSString *)appleID
                          password:(NSString *)password
                    anisetteServer:(NSString *)server
                          bundleID:(NSString *)bundleID
                               log:(void (^)(NSString *stage))log
                           askCode:(void (^)(NSString *prompt, void (^reply)(NSString *code)))askCode
                          pickTeam:(void (^)(NSArray<NSString *> *names, void (^reply)(NSInteger index)))pickTeam
                         pickAppID:(void (^)(NSArray<NSString *> *names, void (^reply)(NSInteger index)))pickAppID
                              done:(void (^)(BOOL ok, NSString *text))done;
@end

// The anisette server the user chose (missing: automatic) and SideStore's server list, kept for next time
static NSString *const CMRServerKey = @"CrystallAnisetteServer";
static NSString *const CMRListKey = @"CrystallAnisetteServerList";
static NSString *const CMRListURL = @"https://servers.sidestore.io/servers.json";

@interface CMRPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property(nonatomic, weak) UIViewController *screen;
@end

@interface CrystallMoreRAM ()
+ (void)importData:(NSData *)data filePassword:(NSString *)filePassword from:(UIViewController *)screen;
@end

@implementation CrystallMoreRAM

static NSString *loadError;

+ (NSString *)frameworkPath {
    return [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"CrystallAccount.framework/CrystallAccount"];
}

+ (BOOL)available {
    return [NSFileManager.defaultManager fileExistsAtPath:self.frameworkPath];
}

+ (Class<CMRBridge>)bridge {
    static Class bridge;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!self.available) return;
        if (!dlopen(self.frameworkPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL)) {
            const char *error = dlerror();
            loadError = error ? @(error) : @"dlopen failed";
            NSLog(@"[MoreRAM] CrystallAccount could not be loaded: %@", loadError);
            return;
        }
        bridge = NSClassFromString(@"CrystallAccountBridge");
        if (!bridge) loadError = @"CrystallAccountBridge not found";
    });
    return bridge;
}

+ (BOOL)hasIncreasedLimit {
    return getEntitlementValue(@"com.apple.developer.kernel.increased-memory-limit");
}

#pragma mark Anisette servers

// SideStore's own servers, used until the list from servers.sidestore.io has been loaded once
+ (NSArray<NSDictionary *> *)builtInServers {
    return @[
        @{@"name": @"SideStore (New)", @"address": @"https://new.ani.sidestore.io"},
        @{@"name": @"jkcoxson", @"address": @"https://mac-ani.jkcoxson.com"},
        @{@"name": @"SideStore", @"address": @"https://ani.sidestore.io"},
        @{@"name": @"SideStore (.app)", @"address": @"https://ani.sidestore.app"},
        @{@"name": @"SideStore (.zip)", @"address": @"https://ani.sidestore.zip"},
        @{@"name": @"SideStore (.xyz)", @"address": @"https://ani.846969.xyz"}
    ];
}

+ (NSArray<NSDictionary *> *)knownServers {
    NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:CMRListKey];
    return saved.count ? saved : self.builtInServers;
}

// Loads SideStore's current server list in the background, for the next time the list is shown
+ (void)refreshServerList {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:CMRListURL]];
    request.timeoutInterval = 10;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *servers = [json isKindOfClass:NSDictionary.class] ? json[@"servers"] : nil;
        if (![servers isKindOfClass:NSArray.class]) return;
        NSMutableArray *list = [NSMutableArray new];
        for (NSDictionary *server in servers) {
            if (![server isKindOfClass:NSDictionary.class]) continue;
            NSString *address = server[@"address"], *name = server[@"name"];
            if (![address isKindOfClass:NSString.class] || ![address hasPrefix:@"http"]) continue;
            [list addObject:@{@"name": [name isKindOfClass:NSString.class] && name.length ? name : address, @"address": address}];
        }
        if (list.count) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSUserDefaults.standardUserDefaults setObject:list forKey:CMRListKey];
            });
        }
    }] resume];
}

// nil: automatic
+ (NSString *)chosenServer {
    NSString *server = [NSUserDefaults.standardUserDefaults stringForKey:CMRServerKey];
    return server.length ? server : nil;
}

+ (NSString *)chosenServerName {
    NSString *chosen = self.chosenServer;
    if (!chosen) return localize(@"crystall.ram.server.auto", nil);
    for (NSDictionary *server in self.knownServers) {
        if ([server[@"address"] isEqualToString:chosen]) return server[@"name"];
    }
    return chosen;
}

// What the sign-in tries, one address per line: the chosen server first, then the others
+ (NSString *)serverList {
    NSMutableOrderedSet *list = [NSMutableOrderedSet new];
    if (self.chosenServer) [list addObject:self.chosenServer];
    // These two run on real Macs; Apple refuses new devices from most of the others (-29003)
    [list addObject:self.builtInServers[0][@"address"]];
    [list addObject:self.builtInServers[1][@"address"]];
    for (NSDictionary *server in self.knownServers) [list addObject:server[@"address"]];
    for (NSDictionary *server in self.builtInServers) [list addObject:server[@"address"]];
    return [list.array componentsJoinedByString:@"\n"];
}

// "ani.example.com" -> "https://ani.example.com"; nil if it is no web address
+ (NSString *)normalizedServer:(NSString *)text {
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return nil;
    if (![text containsString:@"://"]) text = [@"https://" stringByAppendingString:text];
    while ([text hasSuffix:@"/"]) text = [text substringToIndex:text.length - 1];
    NSURL *url = [NSURL URLWithString:text];
    NSString *scheme = url.scheme.lowercaseString;
    if (!url.host.length || !([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])) return nil;
    return text;
}

#pragma mark Alerts

+ (UIViewController *)top:(UIViewController *)screen {
    UIViewController *top = screen;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    return top;
}

+ (void)present:(UIViewController *)alert on:(UIViewController *)screen {
    [[self top:screen] presentViewController:alert animated:YES completion:nil];
}

+ (void)show:(NSString *)title message:(NSString *)message on:(UIViewController *)screen {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:alert on:screen];
}

// Hides `progress` (if shown) while `alert` asks something, then shows it again via `back`
+ (void)ask:(UIAlertController *)alert over:(UIAlertController *)progress on:(UIViewController *)screen {
    if (progress.presentingViewController) {
        [progress dismissViewControllerAnimated:NO completion:^{
            [self present:alert on:screen];
        }];
    } else {
        [self present:alert on:screen];
    }
}

+ (void)openFrom:(UIViewController *)screen {
    NSString *title = localize(@"crystall.ram.title", nil);
    if (!self.bridge) {
        NSString *message = localize(@"crystall.ram.unavailable", nil);
        if (loadError.length) message = [NSString stringWithFormat:@"%@\n\n%@", message, loadError];
        [self show:title message:message on:screen];
        return;
    }

    NSMutableString *status = [NSMutableString stringWithString:
        localize(self.hasIncreasedLimit ? @"crystall.ram.status.on" : @"crystall.ram.status.off", nil)];
    if (@available(iOS 13.0, *)) {
        [status appendFormat:@"\n\n%@", [NSString stringWithFormat:localize(@"crystall.ram.status.free", nil),
            (int)(os_proc_available_memory() / 1048576)]];
    }
    [self refreshServerList];
    [status appendFormat:@"\n\n%@", [NSString stringWithFormat:localize(@"crystall.ram.status.server", nil), self.chosenServerName]];
    NSString *email = [self.bridge savedEmail];
    if (email.length) {
        [status appendFormat:@"\n\n%@", [NSString stringWithFormat:localize(@"crystall.ram.status.account", nil), email]];
    }

    UIAlertController *menu = [UIAlertController alertControllerWithTitle:title message:status preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.signin", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self signInFrom:screen email:[self.bridge savedEmail] password:nil];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.import", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self importFrom:screen];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.server", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self pickServerFrom:screen];
    }]];
    if ([self.bridge hasSavedAccount]) {
        [menu addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.forget", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [self.bridge forgetAccount];
            [self show:title message:localize(@"crystall.ram.forgotten", nil) on:screen];
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:menu on:screen];
}

+ (void)pickServerFrom:(UIViewController *)screen {
    NSString *chosen = self.chosenServer;
    NSString *message = [NSString stringWithFormat:@"%@\n\n%@", localize(@"crystall.ram.server.message", nil),
        [NSString stringWithFormat:localize(@"crystall.ram.status.server", nil), self.chosenServerName]];
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.server", nil)
        message:message preferredStyle:UIAlertControllerStyleAlert];
    NSString *(^mark)(NSString *, BOOL) = ^NSString *(NSString *title, BOOL on) {
        return on ? [@"✓ " stringByAppendingString:title] : title;
    };
    [menu addAction:[UIAlertAction actionWithTitle:mark(localize(@"crystall.ram.server.auto", nil), chosen == nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:CMRServerKey];
    }]];
    BOOL listed = NO;
    for (NSDictionary *server in self.knownServers) {
        NSString *address = server[@"address"];
        BOOL on = [address isEqualToString:chosen];
        listed |= on;
        [menu addAction:[UIAlertAction actionWithTitle:mark(server[@"name"], on) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setObject:address forKey:CMRServerKey];
        }]];
    }
    if (chosen && !listed) {
        [menu addAction:[UIAlertAction actionWithTitle:mark(chosen, YES) style:UIAlertActionStyleDefault handler:nil]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.server.custom", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self typeServerFrom:screen text:listed ? nil : chosen];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:menu on:screen];
}

+ (void)typeServerFrom:(UIViewController *)screen text:(NSString *)text {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.server.custom", nil)
        message:localize(@"crystall.ram.server.custom.message", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = text;
        field.placeholder = @"https://ani.example.com";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *typed = weakAlert.textFields.firstObject.text;
        NSString *server = [self normalizedServer:typed];
        if (!server) {
            [self show:localize(@"crystall.ram.server.custom", nil) message:localize(@"crystall.ram.server.invalid", nil) on:screen];
            return;
        }
        [NSUserDefaults.standardUserDefaults setObject:server forKey:CMRServerKey];
        [self show:localize(@"crystall.ram.server", nil)
           message:[NSString stringWithFormat:localize(@"crystall.ram.status.server", nil), server] on:screen];
    }]];
    [self present:alert on:screen];
}

#pragma mark Sign in

+ (void)signInFrom:(UIViewController *)screen email:(NSString *)email password:(NSString *)password {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.signin.title", nil)
        message:localize(@"crystall.ram.signin.message", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = localize(@"crystall.ram.email", nil);
        field.text = email;
        field.keyboardType = UIKeyboardTypeEmailAddress;
        field.textContentType = UITextContentTypeUsername;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = localize(@"crystall.ram.password", nil);
        field.text = password;
        field.secureTextEntry = YES;
        field.textContentType = UITextContentTypePassword;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.continue", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIAlertController *alert = weakAlert;
        NSString *appleID = [alert.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *secret = alert.textFields[1].text;
        if (!appleID.length || !secret.length) {
            [self signInFrom:screen email:appleID password:nil];
            return;
        }
        [self runFrom:screen appleID:appleID password:secret];
    }]];
    [self present:alert on:screen];
}

+ (void)runFrom:(UIViewController *)screen appleID:(NSString *)appleID password:(NSString *)password {
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.working", nil)
        message:localize(@"crystall.ram.stage.anisette", nil) preferredStyle:UIAlertControllerStyleAlert];
    [self present:progress on:screen];

    // A verification code may be read in another app
    __block UIBackgroundTaskIdentifier task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"Crystall More RAM" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];
    void (^backAgain)(void) = ^{
        if (!progress.presentingViewController) [self present:progress on:screen];
    };

    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier ?: @"";
    [self.bridge enableMoreMemoryForAppleID:appleID password:password anisetteServer:self.serverList bundleID:bundleID
        log:^(NSString *stage) {
            if ([stage hasPrefix:@"server|"]) {
                progress.message = [NSString stringWithFormat:localize(@"crystall.ram.stage.server", nil), [stage substringFromIndex:7]];
            } else {
                progress.message = localize([@"crystall.ram.stage." stringByAppendingString:stage], nil);
            }
        }
        askCode:^(NSString *prompt, void (^reply)(NSString *code)) {
            NSRange bar = [prompt rangeOfString:@"|"];
            NSString *kind = bar.location == NSNotFound ? @"device" : [prompt substringToIndex:bar.location];
            NSString *error = bar.location == NSNotFound ? @"" : [prompt substringFromIndex:bar.location + 1];
            NSString *message = localize([@"crystall.ram.code." stringByAppendingString:kind], nil);
            if (error.length) message = [NSString stringWithFormat:@"%@\n\n%@", error, message];
            UIAlertController *ask = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.code.title", nil)
                message:message preferredStyle:UIAlertControllerStyleAlert];
            [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
                field.keyboardType = UIKeyboardTypeNumberPad;
                field.textContentType = UITextContentTypeOneTimeCode;
            }];
            [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                backAgain();
                reply(nil);
            }]];
            [ask addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                backAgain();
                reply(ask.textFields.firstObject.text ?: @"");
            }]];
            [self ask:ask over:progress on:screen];
        }
        pickTeam:^(NSArray<NSString *> *names, void (^reply)(NSInteger index)) {
            [self pick:names title:localize(@"crystall.ram.pick_team", nil) over:progress on:screen back:backAgain reply:reply];
        }
        pickAppID:^(NSArray<NSString *> *names, void (^reply)(NSInteger index)) {
            [self pick:names title:localize(@"crystall.ram.pick_appid", nil) over:progress on:screen back:backAgain reply:reply];
        }
        done:^(BOOL ok, NSString *text) {
            if (task != UIBackgroundTaskInvalid) {
                [UIApplication.sharedApplication endBackgroundTask:task];
                task = UIBackgroundTaskInvalid;
            }
            void (^result)(void) = ^{
                if (ok) {
                    [self showDone:text on:screen];
                } else if ([text isEqualToString:@"cancelled"]) {
                    return;
                } else if ([text isEqualToString:@"noAppIDs"]) {
                    [self show:localize(@"crystall.ram.failed", nil) message:localize(@"crystall.ram.no_appids", nil) on:screen];
                } else if ([text isEqualToString:@"apple503"]) {
                    [self show:localize(@"crystall.ram.failed", nil) message:localize(@"crystall.ram.apple_busy", nil) on:screen];
                } else {
                    [self show:localize(@"crystall.ram.failed", nil) message:text on:screen];
                }
            };
            if (progress.presentingViewController) {
                [progress dismissViewControllerAnimated:YES completion:result];
            } else {
                result();
            }
        }];
}

+ (void)pick:(NSArray<NSString *> *)names title:(NSString *)title over:(UIAlertController *)progress
          on:(UIViewController *)screen back:(void (^)(void))back reply:(void (^)(NSInteger index))reply {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        [ask addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            back();
            reply((NSInteger)index);
        }]];
    }];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        back();
        reply(-1);
    }]];
    [self ask:ask over:progress on:screen];
}

+ (void)showDone:(NSString *)bundleID on:(UIViewController *)screen {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.title", nil)
        message:[NSString stringWithFormat:localize(@"crystall.ram.done", nil), bundleID] preferredStyle:UIAlertControllerStyleAlert];
    NSURL *sidestore = [NSURL URLWithString:@"sidestore://"];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.open_sidestore", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIApplication.sharedApplication openURL:sidestore options:@{} completionHandler:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self present:alert on:screen];
}

#pragma mark SideStore account files

+ (void)importFrom:(UIViewController *)screen {
    static CMRPickerDelegate *delegate;
    delegate = [CMRPickerDelegate new];
    delegate.screen = screen;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate = delegate;
    picker.allowsMultipleSelection = NO;
    [self present:picker on:screen];
}

+ (void)importData:(NSData *)data filePassword:(NSString *)filePassword from:(UIViewController *)screen {
    NSString *title = localize(@"crystall.ram.import", nil);
    if (!data.length) {
        [self show:title message:localize(@"crystall.ram.import.not_account", nil) on:screen];
        return;
    }
    NSDictionary *result = [self.bridge importSideStoreAccount:data filePassword:filePassword];
    NSString *status = result[@"status"];
    if ([status isEqualToString:@"needsPassword"]) {
        UIAlertController *ask = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.import.password.title", nil)
            message:localize(@"crystall.ram.import.password.message", nil) preferredStyle:UIAlertControllerStyleAlert];
        [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.secureTextEntry = YES;
        }];
        [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
        [ask addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *text = ask.textFields.firstObject.text;
            if (!text.length) return;
            [self importData:data filePassword:text from:screen];
        }]];
        [self present:ask on:screen];
    } else if ([status isEqualToString:@"ok"]) {
        NSString *email = result[@"email"];
        NSString *password = result[@"password"];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:[NSString stringWithFormat:localize(@"crystall.ram.import.done", nil), email] preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.ram.continue", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self signInFrom:screen email:email password:password];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
        [self present:alert on:screen];
    } else {
        NSString *reason = result[@"reason"];
        NSString *key = [reason isEqualToString:@"wrongPassword"] ? @"crystall.ram.import.wrong_password"
                      : [reason isEqualToString:@"missing"] ? @"crystall.ram.import.missing"
                      : @"crystall.ram.import.not_account";
        [self show:title message:localize(key, nil) on:screen];
    }
}

@end

@implementation CMRPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    UIViewController *screen = self.screen;
    if (!screen) return;
    [CrystallMoreRAM importData:data filePassword:nil from:screen];
}

@end
