#import <UIKit/UIKit.h>

// The servers on Home: the ones added there and the ones in the chosen instance's multiplayer list, with who is on.
// A tap starts Minecraft and joins.
@interface CrystallServers : NSObject

// Called on the main thread when a server answered or the list changed
@property(class, nonatomic, copy) void (^changed)(void);

// {name, address, icon (data URL), state (wait, on, off), online, max, ping, text}
+ (NSArray<NSDictionary *> *)list;

// Asks every server again, at most twice a minute
+ (void)refresh;

// Asks for an address and adds it
+ (void)addFrom:(UIViewController *)vc;
+ (void)remove:(NSString *)address;

// The server's own picture as a data URL, nil when it was never seen
+ (NSString *)iconOf:(NSString *)address;

@end
