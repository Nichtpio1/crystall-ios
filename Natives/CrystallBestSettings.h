#import <UIKit/UIKit.h>

// Home and Profiles > Best settings: picks renderer, resolution, memory and view distance for this device
@interface CrystallBestSettings : NSObject
// changed: the player said yes and everything is set
+ (void)askFrom:(UIViewController *)screen changed:(void (^)(void))changed;
@end
