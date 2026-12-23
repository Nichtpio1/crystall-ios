#import <UIKit/UIKit.h>

// Crystall for Windows (windows/ in this repository): a PC in the same network that the player paired once with a code sees
// this device's worlds, screenshots and mods, starts games and shows the running one. The server is pclink/, this is what
// it finds here. On by default (general.pc_link); nothing answers before a code was typed.
@interface CrystallPC : NSObject
// At start and whenever the switch in Settings changes
+ (void)update;
// "192.168.1.20:51515", or nil while it is off
+ (NSString *)address;
// Everything that was paired has to be paired again
+ (void)forgetAll;
+ (NSUInteger)pairedCount;
@end
