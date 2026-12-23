#import <Foundation/Foundation.h>

#import "DBNumberedSlider.h"
#import "HostManagerBridge.h"
#import "LauncherNavigationController.h"
#import "LauncherNewsViewController.h"
#import "LauncherMenuViewController.h"
#import "LauncherPreferences.h"
#import "LauncherPreferencesViewController.h"
#import "CrystallBuiltInJIT.h"
#import "CrystallMoreRAM.h"
#import "CrystallPC.h"
#import "CrystallWatch.h"
#import "CrystallBestSettings.h"
#import "CrystallUpdateCheck.h"
#import "LauncherPrefContCfgViewController.h"
#import "LauncherPrefManageJREViewController.h"
#import "CrystallBackdrop.h"
#import "CrystallFocusStyle.h"
#import "CrystallJavaDownloader.h"
#import "UIKit+hook.h"

#import "config.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

@interface LauncherPreferencesViewController()
@property(nonatomic) NSArray<NSString*> *rendererKeys, *rendererList;
@end

@implementation LauncherPreferencesViewController

- (id)init {
    self = [super init];
    self.title = localize(@"Settings", nil);
    return self;
}

- (NSString *)imageName {
    return @"slider.horizontal.3";
}

// Who paired with this device, by name: remove or block one
- (void)showPCs {
    NSArray<NSDictionary *> *pcs = [CrystallPC pcs];
    UIAlertController *list = [UIAlertController alertControllerWithTitle:localize(@"preference.title.pc_list", nil)
        message:localize(pcs.count ? @"crystall.pc.list" : @"crystall.pc.list.none", nil) preferredStyle:UIAlertControllerStyleAlert];
    for (NSDictionary *pc in pcs) {
        BOOL blocked = [pc[@"blocked"] boolValue];
        NSString *name = pc[@"name"], *title = blocked ? [NSString stringWithFormat:localize(@"crystall.pc.blocked", nil), name] : name;
        [list addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSNumber *seen = pc[@"seen"];
            NSString *when = seen.longLongValue ? [NSString stringWithFormat:localize(@"crystall.pc.seen", nil), [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:seen.doubleValue]
                dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]] : nil;
            UIAlertController *one = [UIAlertController alertControllerWithTitle:name message:when preferredStyle:UIAlertControllerStyleAlert];
            if (blocked) {
                [one addAction:[UIAlertAction actionWithTitle:localize(@"crystall.pc.unblock", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [CrystallPC unblock:pc[@"id"]]; }]];
            } else {
                [one addAction:[UIAlertAction actionWithTitle:localize(@"crystall.pc.remove", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [CrystallPC forget:pc[@"id"] block:NO]; }]];
                [one addAction:[UIAlertAction actionWithTitle:localize(@"crystall.pc.block", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [CrystallPC forget:pc[@"id"] block:YES]; }]];
            }
            [one addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:one animated:YES completion:nil];
        }]];
    }
    [list addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:list animated:YES completion:nil];
}

- (void)viewDidLoad
{
    self.getPreference = ^id(NSString *section, NSString *key){
        NSString *keyFull = [NSString stringWithFormat:@"%@.%@", section, key];
        return getPrefObject(keyFull);
    };
    self.setPreference = ^(NSString *section, NSString *key, id value){
        NSString *keyFull = [NSString stringWithFormat:@"%@.%@", section, key];
        setPrefObject(keyFull, value);
    };
    
    self.hasDetail = YES;
    self.prefDetailVisible = self.navigationController == nil;
    
    self.prefSections = @[@"general", @"video", @"control", @"java", @"debug"];

    self.rendererKeys = getRendererKeys(NO);
    self.rendererList = getRendererNames(NO);
    
    BOOL(^whenNotInGame)() = ^BOOL(){
        return self.navigationController != nil;
    };
    self.prefContents = @[
        @[
            // General settings
            @{@"icon": @"cube"},
            @{@"key": @"check_sha",
              @"hasDetail": @YES,
              @"icon": @"lock.shield",
              @"type": self.typeSwitch,
              @"enableCondition": whenNotInGame
            },
            @{@"key": @"cosmetica",
              @"hasDetail": @YES,
              @"icon": @"eyeglasses",
              @"type": self.typeSwitch,
              @"enableCondition": whenNotInGame
            },
            @{@"key": @"debug_logging",
              @"hasDetail": @YES,
              @"icon": @"doc.badge.gearshape",
              @"type": self.typeSwitch,
              @"action": ^(BOOL enabled){
                  debugLogEnabled = enabled;
                  NSLog(@"[Debugging] Debug log enabled: %@", enabled ? @"YES" : @"NO");
              }
            },
            @{@"key": @"appicon",
              @"hasDetail": @YES,
              @"icon": @"paintbrush",
              @"type": self.typePickField,
              @"enableCondition": ^BOOL(){
                  return UIApplication.sharedApplication.supportsAlternateIcons;
              },
              @"action": ^void(NSString *iconName) {
                  if ([iconName isEqualToString:@"AppIcon-Light"]) {
                      iconName = nil;
                  }
                  [UIApplication.sharedApplication setAlternateIconName:iconName completionHandler:^(NSError * _Nullable error) {
                      if (error == nil) return;
                      NSLog(@"Error in appicon: %@", error);
                      showDialog(localize(@"Error", nil), error.localizedDescription);
                  }];
              },
              @"pickKeys": @[
                  @"AppIcon-Light",
                  @"AppIcon-Christmas",
                  @"AppIcon-Pixel",
                  @"AppIcon-Emerald",
                  @"AppIcon-Mono",
                  @"AppIcon-Dark",
              ],
              @"pickList": @[
                  localize(@"preference.title.appicon-default", nil),
                  localize(@"preference.title.appicon-christmas", nil),
                  localize(@"preference.title.appicon-pixel", nil),
                  localize(@"preference.title.appicon-emerald", nil),
                  localize(@"preference.title.appicon-mono", nil),
                  localize(@"preference.title.appicon-dark", nil)
              ]
            },
            // Is a newer Crystall beta out? (CrystallUpdateCheck.m)
            @{@"key": @"check_updates",
              @"hasDetail": @YES,
              @"icon": @"arrow.down.circle",
              @"type": self.typeButton,
              @"enableCondition": whenNotInGame,
              @"action": ^void(){
                  [CrystallUpdateCheck checkNowFrom:self];
              }
            },
            // Crystall for Windows (CrystallPC.m)
            @{@"key": @"pc_link",
              @"hasDetail": @YES,
              @"icon": @"desktopcomputer",
              @"type": self.typeSwitch,
              @"action": ^void(BOOL on) {
                  [CrystallPC update];
              }
            },
            @{@"key": @"pc_address",
              @"hasDetail": @YES,
              @"icon": @"network",
              @"type": self.typeButton,
              @"action": ^void(){
                  NSString *address = [CrystallPC address];
                  UIAlertController *alert = [UIAlertController alertControllerWithTitle:address ?: localize(@"crystall.pc.no_address", nil)
                      message:localize(address ? @"crystall.pc.address" : @"crystall.pc.no_address.message", nil) preferredStyle:UIAlertControllerStyleAlert];
                  [alert addAction:[UIAlertAction actionWithTitle:localize(@"OK", nil) style:UIAlertActionStyleCancel handler:nil]];
                  [self presentViewController:alert animated:YES completion:nil];
              }
            },
            @{@"key": @"watch",
              @"hasDetail": @YES,
              @"icon": @"ipad.and.iphone",
              @"type": self.typeButton,
              @"action": ^void(){ [CrystallWatch openFrom:self]; }
            },
            @{@"key": @"pc_list",
              @"hasDetail": @YES,
              @"icon": @"person.2",
              @"type": self.typeButton,
              @"action": ^void(){ [self showPCs]; }
            },
            @{@"key": @"pc_day",
              @"hasDetail": @YES,
              @"icon": @"clock",
              @"type": self.typeSwitch,
              @"action": ^void(BOOL on) { [CrystallPC dayChanged:on]; }
            },
            @{@"key": @"language",
              @"hasDetail": @YES,
              @"icon": @"globe",
              @"type": self.typePickField,
              @"pickKeys": @[@"system", @"en", @"de"],
              @"pickList": @[
                  localize(@"preference.title.language-system", nil),
                  @"English",
                  @"Deutsch"
              ],
              @"action": ^void(NSString *language) {
                  // Screens opened from now on use the new language; restarting updates the rest
                  showDialog(localize(@"preference.title.language", nil), localize(@"preference.language.restart", nil));
              }
            },
            @{@"key": @"loading_style",
              @"hasDetail": @YES,
              @"icon": @"cube.transparent",
              @"type": self.typePickField,
              @"pickKeys": @[@"white", @"ice", @"pink"],
              @"pickList": @[
                  localize(@"preference.title.loading_style-white", nil),
                  localize(@"preference.title.loading_style-ice", nil),
                  localize(@"preference.title.loading_style-pink", nil)
              ]
            },
            @{@"key": @"wallpaper",
              @"hasDetail": @YES,
              @"icon": @"sparkles",
              @"type": self.typePickField,
              @"enableCondition": whenNotInGame,
              @"pickKeys": @[@"none", @"aurora", @"nebula", @"silk", @"overworld", @"winter"],
              @"pickList": @[
                  localize(@"preference.title.wallpaper-none", nil),
                  localize(@"preference.title.wallpaper-aurora", nil),
                  localize(@"preference.title.wallpaper-nebula", nil),
                  localize(@"preference.title.wallpaper-silk", nil),
                  localize(@"preference.title.wallpaper-overworld", nil),
                  localize(@"preference.title.wallpaper-winter", nil)
              ],
              @"action": ^void(NSString *name) {
                  [NSNotificationCenter.defaultCenter postNotificationName:CrystallBackdropChangedNotification object:nil];
                  [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
              }
            },
            // Snow everywhere, in December and the first days of January (CrystallSnow.m)
            @{@"key": @"christmas",
              @"hasDetail": @YES,
              @"icon": @"snowflake",
              @"type": self.typeSwitch,
              @"enableCondition": whenNotInGame,
              @"action": ^void(BOOL on) {
                  [NSNotificationCenter.defaultCenter postNotificationName:CrystallBackdropChangedNotification object:nil];
                  [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
              }
            },
            @{@"key": @"focus_ring",
              @"hasDetail": @YES,
              @"icon": @"circle.dashed",
              @"type": self.typeChildPane,
              @"canDismissWithSwipe": @YES,
              @"enableCondition": whenNotInGame,
              @"class": CrystallFocusStyleViewController.class
            },
            @{@"key": @"hidden_sidebar",
              @"hasDetail": @YES,
              @"icon": @"sidebar.leading",
              @"type": self.typeSwitch,
              @"enableCondition": whenNotInGame
            },
            @{@"key": @"reset_warnings",
              @"icon": @"exclamationmark.triangle",
              @"type": self.typeButton,
              @"enableCondition": whenNotInGame,
              @"action": ^void(){
                  resetWarnings();
              }
            },
            @{@"key": @"reset_settings",
              @"icon": @"trash",
              @"type": self.typeButton,
              @"enableCondition": whenNotInGame,
              @"requestReload": @YES,
              @"showConfirmPrompt": @YES,
              @"destructive": @YES,
              @"action": ^void(){
                  loadPreferences(YES);
                  [self.tableView reloadData];
              }
            },
            @{@"key": @"erase_demo_data",
              @"icon": @"trash",
              @"type": self.typeButton,
              @"enableCondition": ^BOOL(){
                  NSString *demoPath = [NSString stringWithFormat:@"%s/.demo", getenv("AME_HOME")];
                  int count = [NSFileManager.defaultManager contentsOfDirectoryAtPath:demoPath error:nil].count;
                  return whenNotInGame() && count > 0;
              },
              @"showConfirmPrompt": @YES,
              @"destructive": @YES,
              @"action": ^void(){
                  NSString *demoPath = [NSString stringWithFormat:@"%s/.demo", getenv("AME_HOME")];
                  NSError *error;
                  if([NSFileManager.defaultManager removeItemAtPath:demoPath error:&error]) {
                      [NSFileManager.defaultManager createDirectoryAtPath:demoPath
                                              withIntermediateDirectories:YES attributes:nil error:nil];
                      [NSFileManager.defaultManager changeCurrentDirectoryPath:demoPath];
                      if (getenv("DEMO_LOCK")) {
                          [(LauncherNavigationController *)self.navigationController fetchLocalVersionList];
                      }
                  } else {
                      NSLog(@"Error in erase_demo_data: %@", error);
                      showDialog(localize(@"Error", nil), error.localizedDescription);
                  }
              }
            }
        ], @[
            // Video and renderer settings
            @{@"icon": @"video"},
            @{@"key": @"best_settings",
              @"hasDetail": @YES,
              @"icon": @"wand.and.stars",
              @"type": self.typeButton,
              @"enableCondition": whenNotInGame,
              @"action": ^void(){
                  __weak LauncherPreferencesViewController *weakSelf = self;
                  [CrystallBestSettings askFrom:self changed:^{ [weakSelf.tableView reloadData]; }];
              }
            },
            @{@"key": @"renderer",
              @"hasDetail": @YES,
              @"icon": @"cpu",
              @"type": self.typePickField,
              @"enableCondition": whenNotInGame,
              @"pickKeys": self.rendererKeys,
              @"pickList": self.rendererList
            },
            @{@"key": @"resolution",
              @"hasDetail": @YES,
              @"icon": @"viewfinder",
              @"type": self.typeSlider,
              @"min": @(25),
              @"max": @(150)
            },
            @{@"key": @"max_framerate",
              @"hasDetail": @YES,
              @"icon": @"timelapse",
              @"type": self.typeSwitch,
              @"enableCondition": ^BOOL(){
                  return whenNotInGame() && (UIScreen.mainScreen.maximumFramesPerSecond > 60);
              }
            },
            @{@"key": @"performance_hud",
              @"hasDetail": @YES,
              @"icon": @"waveform.path.ecg",
              @"type": self.typeSwitch,
              @"enableCondition": ^BOOL(){
                  return [CAMetalLayer instancesRespondToSelector:@selector(developerHUDProperties)];
              }
            },
            @{@"key": @"fullscreen_airplay",
              @"hasDetail": @YES,
              @"icon": @"airplayvideo",
              @"type": self.typeSwitch,
              @"action": ^(BOOL enabled){
                  if (self.navigationController != nil) return;
                  if (UIApplication.sharedApplication.connectedScenes.count < 2) return;
                  if (enabled) {
                      [self.presentingViewController performSelector:@selector(switchToExternalDisplay)];
                  } else {
                      [self.presentingViewController performSelector:@selector(switchToInternalDisplay)];
                  }
              }
            },
            @{@"key": @"silence_other_audio",
              @"hasDetail": @YES,
              @"icon": @"speaker.slash",
              @"type": self.typeSwitch
            },
            @{@"key": @"silence_with_switch",
              @"hasDetail": @YES,
              @"icon": @"speaker.zzz",
              @"type": self.typeSwitch
            },
            @{@"key": @"allow_microphone",
              @"hasDetail": @YES,
              @"icon": @"mic",
              @"type": self.typeSwitch
            },
        ], @[
            // Control settings
            @{@"icon": @"gamecontroller"},
            @{@"key": @"default_gamepad_ctrl",
                @"icon": @"hammer",
                @"type": self.typeChildPane,
                @"enableCondition": whenNotInGame,
                @"canDismissWithSwipe": @NO,
                @"class": LauncherPrefContCfgViewController.class
            },
            @{@"key": @"hardware_hide",
                @"icon": @"eye.slash",
                @"hasDetail": @YES,
                @"type": self.typeSwitch,
            },
            @{@"key": @"controller_look_speed",
                @"hasDetail": @YES,
                @"icon": @"camera.viewfinder",
                @"type": self.typeSlider,
                @"min": @(25),
                @"max": @(300)
            },
            @{@"key": @"controller_cursor_speed",
                @"hasDetail": @YES,
                @"icon": @"cursorarrow.motionlines",
                @"type": self.typeSlider,
                @"min": @(25),
                @"max": @(300)
            },
            @{@"key": @"controller_invert_y",
                @"hasDetail": @YES,
                @"icon": @"arrow.up.arrow.down",
                @"type": self.typeSwitch
            },
            @{@"key": @"controller_motion_aim",
                @"hasDetail": @YES,
                @"icon": @"gyroscope",
                @"type": self.typeSwitch
            },
            @{@"key": @"controller_motion_speed",
                @"hasDetail": @YES,
                @"icon": @"gauge",
                @"type": self.typeSlider,
                @"min": @(25),
                @"max": @(300)
            },
            @{@"key": @"recording_hide",
                @"icon": @"eye.slash",
                @"hasDetail": @YES,
                @"type": self.typeSwitch,
            },
            @{@"key": @"gesture_mouse",
                @"icon": @"cursorarrow.click",
                @"hasDetail": @YES,
                @"type": self.typeSwitch,
            },
            @{@"key": @"gesture_hotbar",
                @"icon": @"hand.tap",
                @"hasDetail": @YES,
                @"type": self.typeSwitch,
            },
            @{@"key": @"disable_haptics",
                @"icon": @"wave.3.left",
                @"hasDetail": @NO,
                @"type": self.typeSwitch,
            },
            @{@"key": @"slideable_hotbar",
                @"hasDetail": @YES,
                @"icon": @"slider.horizontal.below.rectangle",
                @"type": self.typeSwitch
            },
            @{@"key": @"press_duration",
                @"hasDetail": @YES,
                @"icon": @"cursorarrow.click.badge.clock",
                @"type": self.typeSlider,
                @"min": @(100),
                @"max": @(1000),
            },
            @{@"key": @"button_scale",
                @"hasDetail": @YES,
                @"icon": @"aspectratio",
                @"type": self.typeSlider,
                @"min": @(50), // 80?
                @"max": @(500)
            },
            @{@"key": @"mouse_scale",
                @"hasDetail": @YES,
                @"icon": @"arrow.up.left.and.arrow.down.right.circle",
                @"type": self.typeSlider,
                @"min": @(25),
                @"max": @(300)
            },
            @{@"key": @"mouse_speed",
                @"hasDetail": @YES,
                @"icon": @"cursorarrow.motionlines",
                @"type": self.typeSlider,
                @"min": @(25),
                @"max": @(300)
            },
            @{@"key": @"virtmouse_enable",
                @"hasDetail": @YES,
                @"icon": @"cursorarrow.rays",
                @"type": self.typeSwitch
            },
            @{@"key": @"gyroscope_enable",
                @"hasDetail": @YES,
                @"icon": @"gyroscope",
                @"type": self.typeSwitch,
                @"enableCondition": ^BOOL(){
                    return realUIIdiom != UIUserInterfaceIdiomTV;
                }
            },
            @{@"key": @"gyroscope_invert_x_axis",
                @"hasDetail": @YES,
                @"icon": @"arrow.left.and.right",
                @"type": self.typeSwitch,
                @"enableCondition": ^BOOL(){
                    return realUIIdiom != UIUserInterfaceIdiomTV;
                }
            },
            @{@"key": @"gyroscope_sensitivity",
                @"hasDetail": @YES,
                @"icon": @"move.3d",
                @"type": self.typeSlider,
                @"min": @(50),
                @"max": @(300),
                @"enableCondition": ^BOOL(){
                    return realUIIdiom != UIUserInterfaceIdiomTV;
                }
            }
        ], @[
        // Java tweaks
            @{@"icon": @"sparkles"},
            @{@"key": @"download_java",
                @"hasDetail": @YES,
                @"icon": @"arrow.down.circle",
                @"type": self.typeChildPane,
                @"canDismissWithSwipe": @YES,
                @"class": CrystallJavaDownloadViewController.class,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"manage_runtime",
                @"hasDetail": @YES,
                @"icon": @"cube",
                @"type": self.typeChildPane,
                @"canDismissWithSwipe": @YES,
                @"class": LauncherPrefManageJREViewController.class,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"java_args",
                @"hasDetail": @YES,
                @"icon": @"slider.vertical.3",
                @"type": self.typeTextField,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"env_variables",
                @"hasDetail": @YES,
                @"icon": @"terminal",
                @"type": self.typeTextField,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"auto_ram",
                @"hasDetail": @YES,
                @"icon": @"slider.horizontal.3",
                @"type": self.typeSwitch,
                @"enableCondition": whenNotInGame,
                @"warnCondition": ^BOOL(){
                    return !isJailbroken;
                },
                @"warnKey": @"auto_ram_warn",
                @"requestReload": @YES
            },
            @{@"key": @"allocated_memory",
                @"hasDetail": @YES,
                @"icon": @"memorychip",
                @"type": self.typeSlider,
                @"min": @(250),
                @"max": @((NSProcessInfo.processInfo.physicalMemory / 1048576) * 0.85),
                @"enableCondition": ^BOOL(){
                    return !getPrefBool(@"java.auto_ram") && whenNotInGame();
                },
                @"warnCondition": ^BOOL(DBNumberedSlider *view){
                    return view.value >= NSProcessInfo.processInfo.physicalMemory / 1048576 * 0.37;
                },
                @"warnKey": @"mem_warn"
            },
            // More RAM: Apple ID sign-in that turns on Increased Memory Limit (CrystallMoreRAM.m)
            @{@"key": @"more_ram",
                @"hasDetail": @YES,
                @"icon": @"memorychip.fill",
                @"type": self.typeButton,
                @"enableCondition": whenNotInGame,
                @"action": ^void(){
                    [CrystallMoreRAM openFrom:self];
                }
            }
        ], @[
            // Debug settings - only recommended for developer use
            @{@"icon": @"ladybug"},
            // Built-in JIT: Crystall's own helper instead of StikDebug (CrystallBuiltInJIT.m)
            // How Play gets JIT: Crystall's own helper, or StikDebug (also what LiveContainer needs)
            @{@"key": @"jit_method",
                @"hasDetail": @YES,
                @"icon": @"bolt.fill",
                @"type": self.typePickField,
                @"enableCondition": ^BOOL(){
                    return whenNotInGame();
                },
                @"pickKeys": @[@"builtin", @"stikdebug", @"nojit"],
                @"pickList": @[
                    localize(@"preference.title.jit_method-builtin", nil),
                    localize(@"preference.title.jit_method-stikdebug", nil),
                    localize(@"preference.title.jit_method-nojit", nil)
                ]
            },
            @{@"key": @"builtin_jit_pair",
                @"hasDetail": @YES,
                @"icon": @"link",
                @"type": self.typeButton,
                @"enableCondition": ^BOOL(){
                    return CrystallBuiltInJIT.pairingAvailable && whenNotInGame();
                },
                @"action": ^void(){
                    [CrystallBuiltInJIT pairThisDeviceFrom:self];
                }
            },
            @{@"key": @"builtin_jit_import",
                @"hasDetail": @YES,
                @"icon": @"doc.badge.plus",
                @"type": self.typeButton,
                @"enableCondition": ^BOOL(){
                    return CrystallBuiltInJIT.helperInstalled && whenNotInGame();
                },
                @"action": ^void(){
                    [CrystallBuiltInJIT importPairingFileFrom:self];
                }
            },
            @{@"key": @"builtin_jit_check",
                @"hasDetail": @YES,
                @"icon": @"checkmark.seal",
                @"type": self.typeButton,
                @"enableCondition": ^BOOL(){
                    return CrystallBuiltInJIT.helperInstalled && whenNotInGame();
                },
                @"action": ^void(){
                    [CrystallBuiltInJIT checkFrom:self];
                }
            },
            @{@"key": @"builtin_jit_reset",
                @"hasDetail": @YES,
                @"icon": @"arrow.counterclockwise",
                @"type": self.typeButton,
                @"enableCondition": ^BOOL(){
                    return CrystallBuiltInJIT.helperInstalled && whenNotInGame();
                },
                @"action": ^void(){
                    [CrystallBuiltInJIT resetDiskImageFrom:self];
                }
            },
            @{@"key": @"debug_always_attached_jit",
                @"hasDetail": @YES,
                @"icon": @"app.connected.to.app.below.fill",
                @"type": self.typeSwitch,
                @"enableCondition": ^BOOL(){
                    return DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM) && whenNotInGame();
                },
            },
            @{@"key": @"debug_skip_wait_jit",
                @"hasDetail": @YES,
                @"icon": @"forward",
                @"type": self.typeSwitch,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"debug_hide_home_indicator",
                @"hasDetail": @YES,
                @"icon": @"iphone.and.arrow.forward",
                @"type": self.typeSwitch,
                @"enableCondition": ^BOOL(){
                    return
                        self.splitViewController.view.safeAreaInsets.bottom > 0 ||
                        self.view.safeAreaInsets.bottom > 0;
                }
            },
            @{@"key": @"debug_ipad_ui",
                @"hasDetail": @YES,
                @"icon": @"ipad",
                @"type": self.typeSwitch,
                @"enableCondition": whenNotInGame
            },
            @{@"key": @"debug_auto_correction",
                @"hasDetail": @YES,
                @"icon": @"textformat.abc.dottedunderline",
                @"type": self.typeSwitch
            }
        ]
    ];

    [super viewDidLoad];
    if (self.navigationController == nil) {
        self.tableView.alpha = 0.9;
    }
    if (NSProcessInfo.processInfo.isMacCatalystApp) {
        UIButton *closeButton = [UIButton buttonWithType:UIButtonTypeClose];
        closeButton.frame = CGRectOffset(closeButton.frame, 10, 10);
        [closeButton addTarget:self action:@selector(actionClose) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:closeButton];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController == nil) {
        [self.presentingViewController performSelector:@selector(updatePreferenceChanges)];
    }
}

- (void)actionClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark UITableView

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) { // Add to general section
        return [NSString stringWithFormat:@"Crystall %@-%s (%s/%s)\n%@ on %@ (%s)\nPID: %d",
            NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"],
            CONFIG_TYPE, CONFIG_BRANCH, CONFIG_COMMIT,
            UIDevice.currentDevice.completeOSVersion, [HostManager GetModelName], getenv("AME_DETECTEDINST"), getpid()];
    }

    NSString *footerKey = [NSString stringWithFormat:@"preference.section.footer.%@", self.prefSections[section]];
    NSString *footer = localize(footerKey, nil);
    if (footer.length == 0 || [footer isEqualToString:footerKey]) {
        footer = @" ";
    }
    if ([footer isEqualToString:@" "]) {
        return nil;
    }
    return footer;
}

@end
