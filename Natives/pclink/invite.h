// The invitation to watch the game that runs here. A guest needs its code, may only look and listen, and is out for good
// once removed: the code changes then. All of it is only in memory and ends with Crystall.
#pragma once
#import <Foundation/Foundation.h>

enum { CrystallLinkGuests = 4 }; // at once: each one is a stream of its own in the Wi-Fi

@interface CrystallLinkInvite : NSObject
- (instancetype)initWithIdentity:(NSData *)me;
@property(readonly) NSString *code; // "K7QM-2XPD"
- (void)renew;
// What this guest's connection has to be encrypted with. back: one that was in before and has its own key since then
// nil: removed, unknown, or too many wrong codes lately
- (NSData *)keyFor:(NSData *)guest back:(BOOL)back;
// with: what it came in with. NO: the code has changed since, so a connection opened before that is worth nothing
- (BOOL)letIn:(NSData *)guest key:(NSData *)key with:(NSData *)with;
- (BOOL)knows:(NSData *)guest;
- (void)remove:(NSData *)guest;
- (void)wrong;
@property(nonatomic, copy) NSTimeInterval (^now)(void); // for the test
// The same on the guest's side. nil: this cannot be a code. Takes a moment, on purpose
+ (NSData *)keyOf:(NSString *)code host:(NSData *)identity;
// Where the relay keeps which device this code leads to (far.h). As slow as the key, and nothing about the key follows from it
+ (NSString *)placeOf:(NSString *)code;
@end
