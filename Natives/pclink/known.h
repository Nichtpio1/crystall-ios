// The PCs this Crystall knows: a pairing lasts until it is removed, or for a day if the player wants that.
// Where all this is kept comes from outside, so that the test on a Mac uses the same code (CrystallPC.m, test_link.m).
#pragma once
#import <Foundation/Foundation.h>

@interface CrystallLinkKnown : NSObject
// load/save: the list, with "day" when pairings end after a day. key/keep: a secret; keep with nil deletes it
- (instancetype)initWithLoad:(NSDictionary *(^)(void))load save:(void (^)(NSDictionary *))save key:(NSData *(^)(NSString *))key keep:(BOOL (^)(NSString *, NSData *))keep;
// nil: not paired, removed, blocked or over
- (NSData *)keyFor:(NSData *)identity;
- (void)remember:(NSData *)identity name:(NSString *)name key:(NSData *)key;
- (BOOL)isBlocked:(NSData *)identity;
- (void)saw:(NSData *)identity;
- (void)forget:(NSData *)identity block:(BOOL)block;
- (void)unblock:(NSData *)identity;
// {id, name, seen, blocked}, the latest first
- (NSArray<NSDictionary *> *)list;
@property(nonatomic) BOOL day; // turning it on gives every pairing one more day
@property(nonatomic, copy) NSTimeInterval (^now)(void); // for the test
@end

NSData *CrystallLinkIdentity(id text); // the "id" of the list, or nil
