#import <UIKit/UIKit.h>

// The Home background (a picture, GIF or video) behind the whole launcher, not only Home:
// Mods & more, Profiles, Settings and the sidebar turn see-through and glassy over it.
// Home keeps drawing its own copy, so this one rests while Home is showing.
extern NSString *const CrystallBackdropChangedNotification;
// NSUserDefaults BOOL: a video background plays without sound
extern NSString *const CrystallBackdropMutedKey;

@interface CrystallBackdrop : NSObject

// Puts the wallpaper behind the launcher's split view and keeps it up to date
+ (void)installIn:(UIViewController *)split;

// The live wallpaper chosen in Settings (aurora, nebula, silk, overworld, winter), or nil for none.
// It wins over a picked picture, and Home turns see-through over it.
+ (NSString *)chosenWallpaper;
// The one to show: at an event its picture, unless something else was chosen
+ (NSString *)liveWallpaper;
// A picture is behind the launcher right now
+ (BOOL)isShown;
// A page that is about to appear turns see-through at once instead of a moment later
+ (void)pageComing:(UIViewController *)page;

@end
