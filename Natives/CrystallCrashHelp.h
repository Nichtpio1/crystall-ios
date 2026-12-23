#import <UIKit/UIKit.h>

// After Minecraft ended with an error: says in plain words why, with a button that fixes it where that is possible
@interface CrystallCrashHelp : NSObject
// On the main thread, over the log. close: leaves Crystall
+ (void)showFrom:(UIViewController *)screen close:(void (^)(void))close;
@end
