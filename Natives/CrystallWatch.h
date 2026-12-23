#import <UIKit/UIKit.h>

// Plays a game that runs in Crystall on another iPhone or iPad here: finds the device in the same network, pairs with its
// code, starts a game there and shows it (the connection is pclink/link_client.m, the screen steamstream/CrystallStream.m)
@interface CrystallWatch : NSObject
+ (void)openFrom:(UIViewController *)presenter;
@end
