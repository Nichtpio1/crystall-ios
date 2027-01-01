// The PC's side of the connection, for an iPhone or iPad that shows the game of another one
#pragma once
#import "link.h"
#import "wire.h"

typedef NS_ENUM(NSInteger, CrystallLinkProblem) { CrystallLinkFine, CrystallLinkUnreachable, CrystallLinkNotPaired, CrystallLinkNoInvite };

@interface CrystallLinkPeer (Client)
// key: what was kept for the device with this identity, or nil. Without `key` it starts pairing
+ (instancetype)connectTo:(NSString *)address port:(uint16_t)port identity:(NSData *)me key:(NSData *(^)(NSData *identity))key problem:(CrystallLinkProblem *)problem;
// To watch what runs there, with the code of its invitation. back: with the `pairKey` of an earlier visit instead.
// A wrong code shows when the first question is not answered
+ (instancetype)visit:(NSString *)address port:(uint16_t)port identity:(NSData *)me back:(BOOL)back key:(NSData *(^)(NSData *identity))key problem:(CrystallLinkProblem *)problem;
// The same over a socket that is connected already, through the relay (far.h), which it owns from now on. mode: 2 for
// somebody who comes with the code, 3 for one who comes back
+ (instancetype)over:(int)socket identity:(NSData *)me mode:(uint8_t)mode key:(NSData *(^)(NSData *identity))key problem:(CrystallLinkProblem *)problem;
// Only while pairing: the six digits to show, and what to keep once the other device has said yes
@property(nonatomic, readonly) NSString *code;
@property(nonatomic, readonly) NSData *pairKey;
// Asks and waits for the answer (JSON); nil: it said no or the connection is over
- (id)ask:(NSDictionary *)what problem:(NSString **)problem;
// A world from there into a folder here, or from here into a version there. The connection is used up afterwards.
// Returns the name it has now (never over another world), or nil. moved: on this thread, with the bytes so far
- (NSString *)getWorld:(NSString *)world of:(NSString *)version into:(NSString *)saves moved:(void (^)(unsigned long long bytes))moved problem:(NSString **)problem;
- (NSString *)putWorld:(NSString *)path size:(unsigned long long)size into:(NSString *)version moved:(void (^)(unsigned long long bytes))moved problem:(NSString **)problem;
@end

@interface CrystallLinkWire : NSObject <CrystallWire>
// connect: a new connection that has said hello, or nil with what went wrong. Called on a thread of its own
- (instancetype)initWithJava:(BOOL)java guest:(BOOL)guest connect:(CrystallLinkPeer *(^)(NSString **problem))connect;
@end
