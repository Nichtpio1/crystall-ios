#import <UIKit/UIKit.h>

// Tells the user when a newer Crystall beta is out: compares this build's number (CFBundleVersion,
// set by CI: 1.0b28 -> 28) with the newest version in Crystall's SideStore source.
@interface CrystallUpdateCheck : NSObject

// At launch: shows an alert over `screen` if a newer beta is out (once per launch, not for a version
// the user chose to skip). Does nothing for builds without a beta number.
+ (void)checkAtLaunchFrom:(UIViewController *)screen;

// Settings > Check for updates: always shows the result
+ (void)checkNowFrom:(UIViewController *)screen;

// "1.0b28 (28)", for Settings
+ (NSString *)installedVersion;

@end
