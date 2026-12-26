#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <signal.h>
#import "CrystallLoadingView.h"
#import "CrystallBackdrop.h"
#import "CrystallBuiltInJIT.h"
#import "CrystallGames.h"
#import "authenticator/BaseAuthenticator.h"
#import "AFNetworking.h"
#import "ALTServerConnection.h"
#import "CustomControlsViewController.h"
#import "DownloadProgressViewController.h"
#import "JavaGUIViewController.h"
#import "LauncherMenuViewController.h"
#import "LauncherNavigationController.h"
#import "CrystallDeviceExtras.h"
#import "CrystallJavaDownloader.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "MinecraftResourceDownloadTask.h"
#import "MinecraftResourceUtils.h"
#import "PickTextField.h"
#import "PLPickerView.h"
#import "PLProfiles.h"
#import "UIKit+AFNetworking.h"
#import "UIKit+hook.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

#import <objc/runtime.h>
#include <sys/time.h>

#define AUTORESIZE_MASKS UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin

static void *ProgressObserverContext = &ProgressObserverContext;

@interface LauncherNavigationController () <UIDocumentPickerDelegate, UIPickerViewDataSource, PLPickerViewDelegate, UIPopoverPresentationControllerDelegate> {
}

@property(nonatomic) MinecraftResourceDownloadTask* task;
@property(nonatomic) UINavigationController* progressVC;
@property(nonatomic) NSArray* globalToolbarItems;
@property(nonatomic) PLPickerView* versionPickerView;
@property(nonatomic) PickTextField* versionTextField;
// Transparent button over the profile field that shows a native drop-down menu
@property(nonatomic) UIButton* profileMenuButton;
@property(nonatomic) UIButton* buttonInstall;
@property(nonatomic) UIBarButtonItem* buttonInstallItem;
@property(nonatomic) int profileSelectedAt;

@end

@implementation LauncherNavigationController

- (void)viewDidLoad
{
    [super viewDidLoad];

    if ([self respondsToSelector:@selector(setNeedsUpdateOfScreenEdgesDeferringSystemGestures)]) {
        [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    }
    UIToolbar *targetToolbar = self.toolbar;
    BOOL hasLiquidGlass = _UISolariumEnabled && _UISolariumEnabled();
    
    if(hasLiquidGlass) {
        self.versionTextField = [[PickTextField alloc] initWithFrame:CGRectMake(0, 0, MIN(self.view.frame.size.width,self.view.frame.size.height)*0.8 - 40, 36)];
        self.progressViewMain = [[UIProgressView alloc] initWithFrame:CGRectMake(20, -5, self.versionTextField.frame.size.width-40, 0)];
    } else {
        self.versionTextField = [[PickTextField alloc] initWithFrame:CGRectMake(4, 4, self.toolbar.frame.size.width * 0.8 - 8, self.toolbar.frame.size.height - 8)];
        self.progressViewMain = [[UIProgressView alloc] initWithFrame:CGRectMake(0, 0, targetToolbar.frame.size.width, 0)];
    }
    [self.versionTextField addTarget:self.versionTextField action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    self.versionTextField.autoresizingMask = AUTORESIZE_MASKS;
    self.versionTextField.placeholder = @"Specify version...";
    self.versionTextField.leftView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
    self.versionTextField.rightView = [[UIImageView alloc] initWithImage:[[UIImage imageNamed:@"SpinnerArrow"] _imageWithSize:CGSizeMake(30, 30)]];
    self.versionTextField.rightView.frame = CGRectMake(0, 0, self.versionTextField.frame.size.height * 0.9, self.versionTextField.frame.size.height * 0.9);
    self.versionTextField.leftViewMode = UITextFieldViewModeAlways;
    self.versionTextField.rightViewMode = UITextFieldViewModeAlways;
    self.versionTextField.textAlignment = NSTextAlignmentCenter;

    // Tapping the profile field opens a native menu instead of the picker wheel
    self.profileMenuButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.profileMenuButton.frame = self.versionTextField.bounds;
    self.profileMenuButton.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.profileMenuButton.showsMenuAsPrimaryAction = YES;
    [self.versionTextField addSubview:self.profileMenuButton];

    self.versionPickerView = [[PLPickerView alloc] init];
    self.versionPickerView.delegate = self;
    self.versionPickerView.dataSource = self;

    [self reloadProfileList];

    self.versionTextField.inputView = self.versionPickerView;
    [self.versionTextField setupDoneButtonWithTarget:self action:@selector(versionClosePicker)];

    UIView *textFieldContainer = nil;
    if(hasLiquidGlass) {
        textFieldContainer = [[UIView alloc] initWithFrame:self.versionTextField.frame];
        [textFieldContainer addSubview:self.progressViewMain];
        self.buttonInstallItem = [[UIBarButtonItem alloc] initWithTitle:localize(@"Play", nil)
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(performInstallOrShowDetails:)];
        self.buttonInstallItem.enabled = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.buttonInstallItem.buttonGlassView.backgroundColor = [UIColor colorWithRed:125/255.0 green:53/255.0 blue:189/255.0 alpha:0.7];
        });
        [textFieldContainer addSubview:self.versionTextField];
        UIBarButtonItem *textFieldItem = [[UIBarButtonItem alloc] initWithCustomView:textFieldContainer];
        self.globalToolbarItems = @[
            textFieldItem,
            self.buttonInstallItem,
        ];
    } else {
        self.buttonInstall = [UIButton buttonWithType:UIButtonTypeSystem];
        setButtonPointerInteraction(self.buttonInstall);
        [self.buttonInstall setTitle:localize(@"Play", nil) forState:UIControlStateNormal];
        self.buttonInstall.autoresizingMask = AUTORESIZE_MASKS;
        self.buttonInstall.backgroundColor = [UIColor colorWithRed:125/255.0 green:53/255.0 blue:189/255.0 alpha:1.0];
        self.buttonInstall.layer.cornerRadius = 10;
        self.buttonInstall.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.buttonInstall.frame = CGRectMake(self.toolbar.frame.size.width * 0.8, 4, self.toolbar.frame.size.width * 0.2, self.toolbar.frame.size.height - 8);
        self.buttonInstall.tintColor = UIColor.whiteColor;
        self.buttonInstall.enabled = NO;
        [self.buttonInstall addTarget:self action:@selector(performInstallOrShowDetails:) forControlEvents:UIControlEventPrimaryActionTriggered];
        [targetToolbar addSubview:self.progressViewMain];
        [targetToolbar addSubview:self.versionTextField];
        [targetToolbar addSubview:self.buttonInstall];
    }
    
    self.progressViewMain.autoresizingMask = AUTORESIZE_MASKS;
    self.progressViewMain.hidden = YES;
    self.progressText = [[UILabel alloc] initWithFrame:self.versionTextField.frame];
    self.progressText.adjustsFontSizeToFitWidth = YES;
    self.progressText.autoresizingMask = AUTORESIZE_MASKS;
    self.progressText.font = [self.progressText.font fontWithSize:16];
    self.progressText.textAlignment = NSTextAlignmentCenter;
    self.progressText.userInteractionEnabled = NO;
    
    if(hasLiquidGlass) {
        [textFieldContainer addSubview:self.progressText];
    } else {
        [targetToolbar addSubview:self.progressText];
    }

    [self fetchRemoteVersionList];
    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(receiveNotification:) 
        name:@"InstallModpack"
        object:nil];

    if ([BaseAuthenticator.current isKindOfClass:MicrosoftAuthenticator.class]) {
        // Perform token refreshment on startup
        [self setInteractionEnabled:NO forDownloading:NO];
        id callback = ^(id status, BOOL success) {
            NSError *error = [status isKindOfClass:NSError.class] ? status : nil;
            status = error ? error.localizedDescription : [status description];
            self.progressText.text = status;
            if (status == nil) {
                [self setInteractionEnabled:YES forDownloading:NO];
            } else if (!success) {
                // Without internet, for example: what is installed can still be played
                [self setInteractionEnabled:YES forDownloading:NO];
                self.progressText.text = nil;
                if ([error.domain isEqualToString:CrystallSignInAgain]) [self askToSignInAgain:status];
                else showDialog(localize(@"Error", nil), status);
            }
        };
        [BaseAuthenticator.current refreshTokenWithCallback:callback];
    }
}

- (void)askToSignInAgain:(NSString *)why { [self askToSignIn:localize(@"login.msa.again.title", nil) why:why]; }

- (void)askToSignIn:(NSString *)title why:(NSString *)why {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:why preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"login.msa.again.later", nil) style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *now = [UIAlertAction actionWithTitle:localize(@"Sign in", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        LauncherMenuViewController *menu = [(UINavigationController *)self.splitViewController.viewControllers.firstObject viewControllers].firstObject;
        if ([menu isKindOfClass:LauncherMenuViewController.class] && menu.accountButton) [menu signInAgain];
    }];
    [alert addAction:now];
    alert.preferredAction = now;
    UIViewController *top = self.view.window.rootViewController ?: self;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    [top presentViewController:alert animated:YES completion:nil];
}

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers animated:(BOOL)animated {
    [super setViewControllers:viewControllers animated:animated];
    if (!viewControllers.firstObject.toolbarItems && self.globalToolbarItems) {
        viewControllers.firstObject.toolbarItems = self.globalToolbarItems;
    }
}

#pragma mark - Pages over the picture

// Pages are see-through over the launcher's picture. While one slides over the other, both would be readable
// at once: the one that leaves fades away quickly, the other one appears.
- (void)fadePages {
    id<UIViewControllerTransitionCoordinator> move = self.transitionCoordinator;
    if (!move.animated || !CrystallBackdrop.isShown) return;
    UIViewController *old = [move viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *next = [move viewControllerForKey:UITransitionContextToViewControllerKey];
    if (!old || !next || old == next || old.navigationController == nil && next.navigationController == nil) return;
    [CrystallBackdrop pageComing:next];
    next.view.alpha = 0;
    if (move.isInteractive) {
        // Follows the finger
        [move animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            old.view.alpha = 0;
            next.view.alpha = 1;
        } completion:nil];
    } else {
        [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ old.view.alpha = 0; } completion:nil];
        [UIView animateWithDuration:0.2 delay:0.08 options:UIViewAnimationOptionCurveEaseOut animations:^{ next.view.alpha = 1; } completion:nil];
    }
    [move animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        // Also after a swipe back that was let go of
        old.view.alpha = next.view.alpha = 1;
        [CrystallBackdrop pageComing:context.isCancelled ? old : next];
    }];
}

- (void)pushViewController:(UIViewController *)page animated:(BOOL)animated {
    [super pushViewController:page animated:animated];
    if (animated) [self fadePages];
}

- (UIViewController *)popViewControllerAnimated:(BOOL)animated {
    UIViewController *page = [super popViewControllerAnimated:animated];
    if (animated && page) [self fadePages];
    return page;
}

- (NSArray<UIViewController *> *)popToRootViewControllerAnimated:(BOOL)animated {
    NSArray *pages = [super popToRootViewControllerAnimated:animated];
    if (animated && pages.count) [self fadePages];
    return pages;
}

- (BOOL)isVersionInstalled:(NSString *)versionId {
    NSString *localPath = [NSString stringWithFormat:@"%s/versions/%@", getenv("GAME_DIR"), versionId];
    BOOL isDirectory;
    [NSFileManager.defaultManager fileExistsAtPath:localPath isDirectory:&isDirectory];
    return isDirectory;
}

- (void)fetchLocalVersionList {
    if (!localVersionList) {
        localVersionList = [NSMutableArray new];
    }
    [localVersionList removeAllObjects];

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *versionPath = [NSString stringWithFormat:@"%s/versions/", getenv("GAME_DIR")];
    NSArray *list = [fileManager contentsOfDirectoryAtPath:versionPath error:Nil];
    for (NSString *versionId in list) {
        if (![self isVersionInstalled:versionId]) continue;
        [localVersionList addObject:@{
            @"id": versionId,
            @"type": @"custom"
        }];
    }
}

- (void)fetchRemoteVersionList {
    [(id)(self.buttonInstall ?: self.buttonInstallItem) setEnabled:NO];
    remoteVersionList = @[
        @{@"id": @"latest-release", @"type": @"release"},
        @{@"id": @"latest-snapshot", @"type": @"snapshot"}
    ].mutableCopy;

    AFHTTPSessionManager *manager = [AFHTTPSessionManager manager];
    [manager GET:@"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json" parameters:nil headers:nil progress:^(NSProgress * _Nonnull progress) {
        self.progressViewMain.progress = progress.fractionCompleted;
    } success:^(NSURLSessionTask *task, NSDictionary *responseObject) {
        [remoteVersionList addObjectsFromArray:responseObject[@"versions"]];
        NSDebugLog(@"[VersionList] Got %d versions", remoteVersionList.count);
        setPrefObject(@"internal.latest_version", responseObject[@"latest"]);
        [(id)(self.buttonInstall ?: self.buttonInstallItem) setEnabled:YES];
    } failure:^(NSURLSessionTask *operation, NSError *error) {
        NSDebugLog(@"[VersionList] Warning: Unable to fetch version list: %@", error.localizedDescription);
        [(id)(self.buttonInstall ?: self.buttonInstallItem) setEnabled:YES];
    }];
}

// Invoked by: startup, instance change event
- (void)reloadProfileList {
    // Reload local version list
    [self fetchLocalVersionList];
    // Reload launcher_profiles.json
    [PLProfiles updateCurrent];
    [self.versionPickerView reloadAllComponents];
    // Reload selected profile info
    self.profileSelectedAt = [PLProfiles.current.profiles.allKeys indexOfObject:PLProfiles.current.selectedProfileName];
    if (self.profileSelectedAt == -1) {
        // This instance has no profiles?
        [self updateProfileMenu];
        return;
    }
    [self.versionPickerView selectRow:self.profileSelectedAt inComponent:0 animated:NO];
    [self pickerView:self.versionPickerView didSelectRow:self.profileSelectedAt inComponent:0];
}

#pragma mark - Options
- (void)enterCustomControls {
    CustomControlsViewController *vc = [[CustomControlsViewController alloc] init];
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.setDefaultCtrl = ^(NSString *name){
        setPrefObject(@"control.default_ctrl", name);
    };
    vc.getDefaultCtrl = ^{
        return getPrefObject(@"control.default_ctrl");
    };
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)enterModInstaller {
    UIDocumentPickerViewController *documentPicker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithMIMEType:@"application/java-archive"]]
        asCopy:YES];
    documentPicker.delegate = self;
    documentPicker.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:documentPicker animated:YES completion:nil];
}

- (void)enterModInstallerWithPath:(NSString *)path hitEnterAfterWindowShown:(BOOL)hitEnter {
    JavaGUIViewController *vc = [[JavaGUIViewController alloc] init];
    vc.filepath = path;
    vc.hitEnterAfterWindowShown = hitEnter;
    if (!vc.requiredJavaVersion) {
        return;
    }
    [self invokeAfterJITEnabled:^{
        vc.modalPresentationStyle = UIModalPresentationFullScreen;
        NSLog(@"[ModInstaller] launching %@", vc.filepath);
        [self presentViewController:vc animated:YES completion:nil];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    [self enterModInstallerWithPath:url.path hitEnterAfterWindowShown:NO];
}

- (void)setInteractionEnabled:(BOOL)enabled forDownloading:(BOOL)downloading {
    self.versionTextField.alpha = enabled ? 1 : 0.2;
    self.versionTextField.enabled = enabled;
    self.profileMenuButton.enabled = enabled;
    self.progressViewMain.hidden = enabled;
    self.progressText.text = nil;
    if (downloading) {
        if(self.buttonInstall) {
            [self.buttonInstall setTitle:localize(enabled ? @"Play" : @"Details", nil) forState:UIControlStateNormal];
            self.buttonInstall.enabled = YES;
        } else {
            self.buttonInstallItem.title = localize(enabled ? @"Play" : @"Details", nil);
            self.buttonInstallItem.enabled = YES;
        }
    } else {
        self.buttonInstall.enabled = enabled;
        self.buttonInstallItem.enabled = enabled;
    }
    UIApplication.sharedApplication.idleTimerDisabled = !enabled;
}

- (void)launchMinecraft:(UIButton *)sender {
    if (!self.versionTextField.hasText) {
        [self.versionTextField becomeFirstResponder];
        return;
    }

    if (BaseAuthenticator.current == nil) {
        // Present the account selector if none selected
        UIViewController *view = [(UINavigationController *)self.splitViewController.viewControllers[0]
        viewControllers][0];
        [view performSelector:@selector(selectAccount:) withObject:sender];
        return;
    }

    if (!BaseAuthenticator.mayPlay) {
        [self askToSignIn:localize(@"login.needs_minecraft.title", nil) why:localize(@"login.needs_minecraft", nil)];
        return;
    }

    // A word first when the iPad is hot or in Low Power Mode (once per app run)
    static BOOL confirmed;
    if (!confirmed) {
        __weak LauncherNavigationController *weakNav = self;
        [CrystallDeviceExtras confirmPlayFrom:self play:^{
            confirmed = YES;
            [weakNav launchMinecraft:sender];
            confirmed = NO;
        }];
        return;
    }

    // Profiles from elsewhere can be stored under another key than their name, or name no version
    NSDictionary *profile = PLProfiles.current.profiles[self.versionTextField.text];
    NSArray *allProfiles = PLProfiles.current.profiles.allValues;
    if (!profile && self.profileSelectedAt >= 0 && self.profileSelectedAt < allProfiles.count) profile = allProfiles[self.profileSelectedAt];
    NSString *versionId = profile[@"lastVersionId"];
    if (![versionId isKindOfClass:NSString.class] || versionId.length == 0) versionId = @"latest-release";
    if ([self installMissingLoader:versionId]) {
        return;
    }

    [self setInteractionEnabled:NO forDownloading:YES];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];

    NSDictionary *object = [remoteVersionList filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"(id == %@)", versionId]].firstObject;
    if (!object) {
        object = @{
            @"id": versionId,
            @"type": @"custom"
        };
    }

    self.task = [MinecraftResourceDownloadTask new];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __weak LauncherNavigationController *weakSelf = self;
        self.task.handleError = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf setInteractionEnabled:YES forDownloading:YES];
                weakSelf.task = nil;
                weakSelf.progressVC = nil;
            });
        };
        [self.task downloadVersion:object];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.progressViewMain.observedProgress = self.task.progress;
            [self.task.progress addObserver:self
                forKeyPath:@"fractionCompleted"
                options:NSKeyValueObservingOptionInitial
                context:ProgressObserverContext];
        });
    });
}

// A profile on Forge or NeoForge whose version is not installed (a Modrinth modpack names it but cannot install it, and
// Play then stopped with "1.20.1-forge-47.4.20.json does not exist"): fetch that version's installer from Forge's or
// NeoForge's own server and run it, as the Forge menu does. NO for any other version, or one that is there.
- (BOOL)installMissingLoader:(NSString *)versionId {
    if (![versionId isKindOfClass:NSString.class] || versionId.length == 0) return NO;
    NSString *json = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), versionId];
    if ([NSFileManager.defaultManager fileExistsAtPath:json]) return NO;
    // Only plain version names go into the address
    if ([versionId rangeOfString:@"^[0-9A-Za-z._+-]+$" options:NSRegularExpressionSearch].location == NSNotFound) return NO;

    NSString *name, *version, *url;
    NSRange forge = [versionId rangeOfString:@"-forge-"];
    if (forge.location != NSNotFound && forge.location > 0) {
        NSString *full = [NSString stringWithFormat:@"%@-%@", [versionId substringToIndex:forge.location],
                          [versionId substringFromIndex:NSMaxRange(forge)]];
        name = @"Forge";
        version = full;
        url = [NSString stringWithFormat:@"https://maven.minecraftforge.net/net/minecraftforge/forge/%1$@/forge-%1$@-installer.jar", full];
    } else if ([versionId hasPrefix:@"neoforge-"] && versionId.length > 9) {
        name = @"NeoForge";
        version = [versionId substringFromIndex:9];
        url = [NSString stringWithFormat:@"https://maven.neoforged.net/releases/net/neoforged/neoforge/%1$@/neoforge-%1$@-installer.jar", version];
    } else {
        return NO;
    }

    NSLog(@"[Loader] %@ is not installed: getting %@ %@'s installer", versionId, name, version);
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:localize(@"crystall.loader.install.title", nil), name]
        message:[NSString stringWithFormat:localize(@"crystall.loader.install", nil), name, version] preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:wait animated:YES completion:nil];

    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"loader-installer.jar"];
    NSURLSessionDownloadTask *task = [NSURLSession.sharedSession downloadTaskWithURL:[NSURL URLWithString:url]
        completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSError *moveError;
        if (!error && status == 200 && location) {
            [NSFileManager.defaultManager removeItemAtPath:outPath error:nil];
            [NSFileManager.defaultManager moveItemAtPath:location.path toPath:outPath error:&moveError];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [wait dismissViewControllerAnimated:YES completion:^{
                if (error || status != 200 || moveError) {
                    NSString *why = error.localizedDescription ?: moveError.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status];
                    NSLog(@"[Loader] %@ %@'s installer did not download: %@", name, version, why);
                    showDialog(localize(@"Error", nil), [NSString stringWithFormat:localize(@"crystall.loader.install.failed", nil), name, why]);
                    return;
                }
                [self enterModInstallerWithPath:outPath hitEnterAfterWindowShown:YES];
            }];
        });
    }];
    [task resume];
    return YES;
}

- (void)performInstallOrShowDetails:(id)sender {
    BOOL usesBarButtonItem = [sender isKindOfClass:UIBarButtonItem.class];
    if (self.task) {
        if (!self.progressVC) {
            UIViewController *vc = [[DownloadProgressViewController alloc] initWithTask:self.task];
            self.progressVC = [[UINavigationController alloc] initWithRootViewController:vc];
            self.progressVC.modalPresentationStyle = UIModalPresentationPopover;
        } else if (self.progressVC.popoverPresentationController._isDismissing) {
            // FIXME: stock bug? it crashes when users dismisses and presents this vc too fast
            // "UIPopoverPresentationController () should have a non-nil sourceView or barButtonItem set before the presentation occurs."
            return;
        }
        
        if (usesBarButtonItem) {
            self.progressVC.popoverPresentationController.barButtonItem = sender;
        } else {
            self.progressVC.popoverPresentationController.sourceView = sender;
        }
        [self presentViewController:self.progressVC animated:YES completion:nil];
    } else {
        if (usesBarButtonItem) {
            sender = ((UIBarButtonItem *)sender).buttonGlassView;
        }
        [self launchMinecraft:sender];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != ProgressObserverContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }

    // Calculate download speed and ETA
    static CGFloat lastMsTime;
    static NSUInteger lastSecTime, lastCompletedUnitCount;
    NSProgress *progress = self.task.textProgress;
    struct timeval tv;
    gettimeofday(&tv, NULL); 
    NSInteger completedUnitCount = self.task.progress.totalUnitCount * self.task.progress.fractionCompleted;
    progress.completedUnitCount = completedUnitCount;
    if (lastSecTime < tv.tv_sec) {
        CGFloat currentTime = tv.tv_sec + tv.tv_usec / 1000000.0;
        NSInteger throughput = (completedUnitCount - lastCompletedUnitCount) / (currentTime - lastMsTime);
        progress.throughput = @(throughput);
        progress.estimatedTimeRemaining = @((progress.totalUnitCount - completedUnitCount) / throughput);
        lastCompletedUnitCount = completedUnitCount;
        lastSecTime = tv.tv_sec;
        lastMsTime = currentTime;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        self.progressText.text = progress.localizedAdditionalDescription;

        if (!progress.finished) return;
        [self.progressVC dismissModalViewControllerAnimated:NO];

        self.progressViewMain.observedProgress = nil;
        if (self.task.metadata) {
            [self rememberLastPlayed];
            __block NSDictionary *metadata = self.task.metadata;
            // Java is downloaded the first time a version needs it, then kept
            [CrystallJavaDownloader ensureJavaForMetadata:metadata from:self ready:^{
                [self invokeAfterJITEnabled:^{
                    UIKit_launchMinecraftSurfaceVC(self.view.window, metadata);
                }];
            }];
        } else {
            [self reloadProfileList];
        }
        self.task = nil;
        [self setInteractionEnabled:YES forDownloading:YES];
    });
}

- (void)receiveNotification:(NSNotification *)notification {
    if (![notification.name isEqualToString:@"InstallModpack"]) {
        return;
    }
    [self setInteractionEnabled:NO forDownloading:YES];
    self.task = [MinecraftResourceDownloadTask new];
    NSDictionary *userInfo = notification.userInfo;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __weak LauncherNavigationController *weakSelf = self;
        self.task.handleError = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf setInteractionEnabled:YES forDownloading:YES];
                weakSelf.task = nil;
                weakSelf.progressVC = nil;
            });
        };
        [self.task downloadModpackFromAPI:notification.object detail:userInfo[@"detail"] atIndex:[userInfo[@"index"] unsignedLongValue]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.progressViewMain.observedProgress = self.task.progress;
            [self.task.progress addObserver:self
                forKeyPath:@"fractionCompleted"
                options:NSKeyValueObservingOptionInitial
                context:ProgressObserverContext];
        });
    });
}

- (void)invokeAfterJITEnabled:(void(^)(void))handler {
    // The games' engine stays in this app run once loaded (its signal handlers, threads and memory with it), and Java has
    // crashed beside it: offer a fresh start first
    if (!CrystallGames.engineLoaded) {
        [self startJavaAfterJIT:handler];
        return;
    }
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:localize(@"crystall.games.java_after.title", nil)
        message:localize(@"crystall.games.java_after", nil) preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"crystall.games.java_after.close", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSLog(@"[Games] Closing Crystall, so that Minecraft starts without the game engine");
        exit(0);
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"crystall.games.java_after.anyway", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSLog(@"[Games] Starting Java with the game engine loaded");
        [self startJavaAfterJIT:handler];
    }]];
    UIViewController *top = self;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    [top presentViewController:ask animated:YES completion:nil];
}

- (void)startJavaAfterJIT:(void(^)(void))handler {
    BOOL hasTrollStoreJIT = getEntitlementValue(@"jb.pmap_cs.custom_trust");
    BOOL isLiveContainer = getenv("LC_HOME_PATH") != NULL;
    // Asking StikDebug, also what built-in JIT falls back to
    NSURL *stikDebugURL = nil;
    BOOL builtInJIT = NO;

    // A game had JIT with the engine's script: it cannot serve Java, so it goes and Java asks with its own
    if (CrystallGames.engineJITAttached && ![CrystallGames releaseEngineJIT]) {
        NSLog(@"[JIT] The engine's JIT script did not detach; Java may not start until Crystall is opened again");
    }
    if (CrystallGames.engineLoaded) {
        // The engine's SIGTRAP handler steps over a JIT request no debugger took, with no answer: Java's code or library
        // would then fail later with a SIGBUS that hides why. Without it such a request stops right there.
        signal(SIGTRAP, SIG_DFL);
    }

    // No JIT, but this build came without the Zero VM (the Makefile leaves it out if its download fails).
    // Say so instead of quietly asking for JIT after all.
    if (!isJITEnabled(false) && [getPrefObject(@"debug.jit_method") isEqual:@"nojit"] && !CrystallBuiltInJIT.noJITJavaHome) {
        self.progressText.text = @"";
        [self setInteractionEnabled:YES forDownloading:NO];
        showDialog(localize(@"Error", nil), localize(@"crystall.nojit.needs_java_ipa", nil));
        return;
    }

    localVersionList = remoteVersionList = nil;

    // No JIT (Settings > Debug): Java's Zero VM needs none
    if (isJITEnabled(false) || CrystallBuiltInJIT.noJITJavaHome) {
        [ALTServerManager.sharedManager stopDiscovering];
        handler();
        return;
    } else if (hasTrollStoreJIT) {
        NSURL *jitURL = [NSURL URLWithString:[NSString stringWithFormat:@"apple-magnifier://enable-jit?bundle-id=%@", NSBundle.mainBundle.bundleIdentifier]];
        [UIApplication.sharedApplication openURL:jitURL options:@{} completionHandler:nil];
        // Do not return, wait for TrollStore to enable JIT and jump back
    } else if (getPrefBool(@"debug.debug_skip_wait_jit")) {
        NSLog(@"Debug option skipped waiting for JIT. Java might not work.");
        handler();
        return;
    } else if (@available(iOS 17.4, *)) {
        NSString *scriptDataString = @"";
        if(DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
            NSData *scriptData = [NSData dataWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]];
            scriptDataString = [@"&script-data=" stringByAppendingString:[scriptData base64EncodedStringWithOptions:0]];
        }
        stikDebugURL = [NSURL URLWithString:[NSString stringWithFormat:@"stikjit://enable-jit?bundle-id=%@&pid=%d%@", NSBundle.mainBundle.bundleIdentifier, getpid(), scriptDataString]];
        // Built-in JIT (Crystall's own helper, Settings > Debug) instead of StikDebug, once set up
        builtInJIT = CrystallBuiltInJIT.shouldUse;
        if (!builtInJIT) {
            [UIApplication.sharedApplication openURL:stikDebugURL options:@{} completionHandler:nil];
        }
    } else {
        // Assuming 16.7-17.3.1. SideStore still lacks this URL scheme at the time of writing, so it only jumps to SideStore.
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:[NSString stringWithFormat:@"sidestore://sidejit-enable?pid=%d", getpid()]] options:@{} completionHandler:nil];
    }

    self.progressText.text = localize(@"launcher.wait_jit.title", nil);

    UIAlertController* alert = [UIAlertController alertControllerWithTitle:localize(@"launcher.wait_jit.title", nil)
        message:hasTrollStoreJIT ? localize(@"launcher.wait_jit_trollstore.message", nil) : localize(@"launcher.wait_jit.message", nil)
        preferredStyle:UIAlertControllerStyleAlert];
/* TODO:
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:^{
        
    }];
    [alert addAction:cancel];
*/
    [self presentViewController:alert animated:YES completion:nil];

    if (builtInJIT) {
        alert.message = localize(@"crystall.jit.builtin.waiting", nil);
        [CrystallBuiltInJIT enableJITOrElse:^(NSString *reason) {
            // It did not work: say why, and ask StikDebug like before
            alert.message = [NSString stringWithFormat:localize(@"crystall.jit.builtin.fallback", nil), reason];
            [UIApplication.sharedApplication openURL:stikDebugURL options:@{} completionHandler:nil];
        }];
    }

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        while (!isJITEnabled(false)) {
            // Perform check for every 200ms
            usleep(1000*200);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [alert dismissViewControllerAnimated:YES completion:handler];
        });
    });
}

#pragma mark - UIPopoverPresentationControllerDelegate
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller traitCollection:(UITraitCollection *)traitCollection {
    return UIModalPresentationNone;
}

#pragma mark - UIPickerView stuff
- (void)pickerView:(PLPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    self.profileSelectedAt = row;
    //((UIImageView *)self.versionTextField.leftView).image = [pickerView imageAtRow:row column:component];
    ((UIImageView *)self.versionTextField.leftView).image = [pickerView imageAtRow:row column:component];
    self.versionTextField.text = [self pickerView:pickerView titleForRow:row forComponent:component];
    PLProfiles.current.selectedProfileName = self.versionTextField.text;
    [self updateProfileMenu];
}

#pragma mark - Profile menu

- (UIImage *)menuImageForProfile:(NSDictionary *)profile {
    UIImage *image = nil;
    NSString *icon = profile[@"icon"];
    // Profile icons are usually inline "data:" URLs; remote icons fall back to the default
    if ([icon isKindOfClass:NSString.class] && [icon hasPrefix:@"data:"]) {
        NSData *data = [NSData dataWithContentsOfURL:[NSURL URLWithString:icon]];
        if (data) image = [UIImage imageWithData:data];
    }
    if (!image) image = CrystallCrystalIcon(40);
    return [[image _imageWithSize:CGSizeMake(28, 28)] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

- (void)updateProfileMenu {
    if (!self.profileMenuButton) return;
    NSArray *profiles = PLProfiles.current.profiles.allValues;
    NSMutableArray<UIMenuElement *> *actions = [NSMutableArray new];
    for (NSInteger row = 0; row < profiles.count; row++) {
        __weak LauncherNavigationController *weakSelf = self;
        UIAction *action = [UIAction actionWithTitle:profiles[row][@"name"] ?: @""
                                               image:[self menuImageForProfile:profiles[row]]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
            [weakSelf.versionPickerView selectRow:row inComponent:0 animated:NO];
            [weakSelf pickerView:weakSelf.versionPickerView didSelectRow:row inComponent:0];
        }];
        action.state = (row == self.profileSelectedAt) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    self.profileMenuButton.menu = [UIMenu menuWithTitle:localize(@"Profiles", nil) children:actions];
    [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
}

#pragma mark - Home page

- (void)playFromHome {
    id playButton = self.buttonInstall ?: (id)self.buttonInstallItem;
    if (![playButton isEnabled]) return;
    [self performInstallOrShowDetails:playButton];
}

- (BOOL)readyToPlay {
    id playButton = self.buttonInstall ?: (id)self.buttonInstallItem;
    return self.task == nil && self.versionTextField.enabled && [playButton isEnabled] && PLProfiles.current.profiles.count > 0;
}

- (void)selectProfileNamed:(NSString *)name {
    NSUInteger row = [PLProfiles.current.profiles.allKeys indexOfObject:name];
    if (row == NSNotFound || !self.versionTextField.enabled) return;
    [self.versionPickerView selectRow:row inComponent:0 animated:NO];
    [self pickerView:self.versionPickerView didSelectRow:row inComponent:0];
}

- (void)rememberLastPlayed {
    NSString *name = PLProfiles.current.selectedProfileName;
    if (name.length == 0) return;
    NSMutableDictionary *played = [[NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.lastPlayed"] mutableCopy] ?: [NSMutableDictionary new];
    played[name] = @(NSDate.date.timeIntervalSince1970);
    [NSUserDefaults.standardUserDefaults setObject:played forKey:@"crystall.lastPlayed"];
}

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView {
    return 1;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    return PLProfiles.current.profiles.count;
}

- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
    return PLProfiles.current.profiles.allValues[row][@"name"];
}

- (void)pickerView:(UIPickerView *)pickerView enumerateImageView:(UIImageView *)imageView forRow:(NSInteger)row forComponent:(NSInteger)component {
    UIImage *fallbackImage = CrystallCrystalIcon(40);
    NSString *urlString = PLProfiles.current.profiles.allValues[row][@"icon"];
    [imageView setImageWithURL:[NSURL URLWithString:urlString] placeholderImage:fallbackImage];
}

- (void)versionClosePicker {
    [self.versionTextField endEditing:YES];
    [self pickerView:self.versionPickerView didSelectRow:[self.versionPickerView selectedRowInComponent:0] inComponent:0];
}

#pragma mark - View controller UI mode

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [sidebarViewController updateAccountInfo];
    if (self.globalToolbarItems) {
        if (!self.viewControllers.firstObject.toolbarItems) {
            self.viewControllers.firstObject.toolbarItems = self.globalToolbarItems;
        }
        // Size the profile field to the *visible* width: on iOS 26 this view extends
        // underneath the sidebar, so use the safe area instead of the full frame.
        UIEdgeInsets safe = self.view.safeAreaInsets;
        CGFloat visibleWidth = self.view.bounds.size.width - safe.left - safe.right;
        CGFloat width = floor(MAX(160, MIN(460, visibleWidth - 160)));
        UIView *container = self.versionTextField.superview;
        if (fabs(container.frame.size.width - width) > 0.5) {
            // resize textFieldContainer to fit, need dispatch queue or it freezes for some reason...
            dispatch_async(dispatch_get_main_queue(), ^{
                container.frame = CGRectMake(0, 0, width, 36);
                [self.toolbar setNeedsLayout];
            });
        }
    }
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    // The sidebar was shown or hidden: re-center the bottom bar in the visible area
    [self.view setNeedsLayout];
    [self.toolbar setNeedsLayout];
}

@end
