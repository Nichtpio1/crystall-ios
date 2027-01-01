#import <UIKit/UIKit.h>

// Crystall for Windows (windows/ in this repository): a PC in the same network that the player paired once with a code sees
// this device's worlds, screenshots and mods, starts games and shows the running one. The server is pclink/, this is what
// it finds here. On by default (general.pc_link); nothing answers before a code was typed.
@interface CrystallPC : NSObject
// At start and whenever the switch on Home > My PC changes
+ (void)update;
// "192.168.1.20:51515", or nil while it is off
+ (NSString *)address;
// The paired and blocked PCs: {id, name, seen, blocked}
+ (NSArray<NSDictionary *> *)pcs;
// Removing ends its connections at once; a blocked PC cannot even ask to pair again
+ (void)forget:(NSString *)pc block:(BOOL)block;
+ (void)unblock:(NSString *)pc;
// Others may watch the game that runs here, with a code (CrystallShare.m). In memory only: over with Crystall
+ (NSString *)inviteCode; // nil: nobody is invited
+ (void)invite:(void (^)(BOOL good))done; // makes a code, or a new one; on the main thread when it is there
+ (void)endInvite; // everybody who came with it is out
+ (BOOL)everywhere; // friends in other networks can come in as well: this device is known at the relay
// Who is there: {id, name, guest, since (only while they see the game)}
+ (NSArray<NSDictionary *> *)viewers;
// Ends it for this one. A guest cannot come back: the code changes, for the others who are in nothing does
+ (void)kick:(NSString *)viewer done:(void (^)(void))done;
+ (BOOL)gameRuns;
+ (NSString *)viewersChanged; // a notification: somebody came or left
// general.pc_day: pairings end after a day
+ (void)dayChanged:(BOOL)on;
// For CrystallWatch.m: who this device is, and the keys of devices it is paired with, in the keychain
// This device's versions: key, name, version, path
+ (NSArray<NSDictionary *> *)versions;
+ (NSData *)identity;
+ (NSData *)secret:(NSString *)account;
+ (void)keep:(NSData *)secret as:(NSString *)account;
@end
