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

static NSString *const CMRServerKey = @"CrystallAnisetteServer";
static NSString *const CMRDefaultServer = @"https://new.ani.sidestore.io";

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

+ (NSString *)server {
    NSString *server = [NSUserDefaults.standardUserDefaults stringForKey:CMRServerKey];
    return server.length ? server : CMRDefaultServer;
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
        [self editServerFrom:screen];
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

+ (void)editServerFrom:(UIViewController *)screen {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:localize(@"crystall.ram.server", nil)
        message:localize(@"crystall.ram.server.message", nil) preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self.server;
        field.placeholder = CMRDefaultServer;
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && ![text isEqualToString:CMRDefaultServer]) {
            [NSUserDefaults.standardUserDefaults setObject:text forKey:CMRServerKey];
        } else {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:CMRServerKey];
        }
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
    [self.bridge enableMoreMemoryForAppleID:appleID password:password anisetteServer:self.server bundleID:bundleID
        log:^(NSString *stage) {
            progress.message = localize([@"crystall.ram.stage." stringByAppendingString:stage], nil);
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
