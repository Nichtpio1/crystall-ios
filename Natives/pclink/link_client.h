// The PC's side of the connection, for an iPhone or iPad that shows the game of another one
#pragma once
#import "link.h"
#import "wire.h"

typedef NS_ENUM(NSInteger, CrystallLinkProblem) { CrystallLinkFine, CrystallLinkUnreachable, CrystallLinkNotPaired };

@interface CrystallLinkPeer (Client)
// key: what was kept for the device with this identity, or nil. Without `key` it starts pairing
+ (instancetype)connectTo:(NSString *)address port:(uint16_t)port identity:(NSData *)me key:(NSData *(^)(NSData *identity))key problem:(CrystallLinkProblem *)problem;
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
- (instancetype)initWithJava:(BOOL)java connect:(CrystallLinkPeer *(^)(NSString **problem))connect;
@end
