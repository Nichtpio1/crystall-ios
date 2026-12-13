#import <UIKit/UIKit.h>

// More RAM, built in (like GetMoreRam): signs in to the user's Apple ID and turns on Apple's
// "Increased Memory Limit" for Crystall's App ID; after SideStore refreshes Crystall, iOS lets it
// use more memory. The sign-in is in Frameworks/CrystallAccount.framework (Natives/ramhelper),
// loaded only when used. An account exported from SideStore (.sideconf) can be imported.
@interface CrystallMoreRAM : NSObject

// CrystallAccount.framework is in this build
+ (BOOL)available;
// This copy of Crystall already runs with the increased memory limit
+ (BOOL)hasIncreasedLimit;

// Settings > More RAM: status, sign in, import a .sideconf, anisette server, forget the account
+ (void)openFrom:(UIViewController *)screen;

@end
