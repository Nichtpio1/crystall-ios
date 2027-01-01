// Crystall for Windows (windows/) and Crystall on another device (link_client.m): what a PC in the same network may do with this Crystall once the player has typed its
// code here. This is the server; what it offers comes from CrystallLinkHome (CrystallPC.m, or a test).
// The connection is described in windows/Crystall.Link/SecureLink.cs.
#pragma once
#import <Foundation/Foundation.h>
#import "invite.h"
#import "known.h"

enum { LINK_JSON = 1, LINK_BYTES = 2, LINK_VIDEO = 3, LINK_AUDIO = 4, LINK_INPUT = 5, LINK_ERROR = 6, LINK_PONG = 7, LINK_POINTER = 8, LINK_END = 9 };

// One connection. Sending is safe from any thread.
@interface CrystallLinkPeer : NSObject
@property(nonatomic, readonly) NSData *identity;
// Came with an invitation: may look and listen, and nothing else (serveGuest: in link.m)
@property(nonatomic, readonly) BOOL guest;
// Came through the relay (far.h), so from anywhere. Only guests may: own devices stay in the own network
@property(nonatomic) BOOL far;
@property(atomic) NSString *name;
@property(atomic) NSDate *watches; // since when the game is shown there
- (BOOL)send:(uint8_t)kind bytes:(const void *)bytes length:(size_t)length;
- (BOOL)sendJSON:(id)object;
// The next message; its first byte is the kind. nil: the connection is over
- (NSData *)receive;
- (void)close;
@end

// All of these are called on a connection's own thread and may take their time
@protocol CrystallLinkHome
- (NSDictionary *)state;
// {key, name, version, path}: path is the version's game folder
- (NSArray<NSDictionary *> *)versions;
- (NSArray<NSDictionary *> *)games;
- (NSData *)iconOfVersion:(NSString *)key;
// The end of the log since Crystall was opened, or of the time before
- (NSData *)logBefore:(BOOL)before;
// {instance, world} or {game}; returns what went wrong, or nil
- (NSString *)play:(NSDictionary *)ask;
// Without tests: what the benchmark can try and its last results, as a dictionary. {tests, length} starts it.
// A text says what went wrong
- (id)benchmark:(NSDictionary *)ask;
// Asks the player for the code this PC shows; nil: refused. Returns when that is over, or `gone` says the PC left
- (NSString *)codeForPC:(NSString *)name gone:(BOOL (^)(void))gone;
// Who is paired, removed or blocked
- (CrystallLinkKnown *)known;
- (NSData *)ownIdentity;
// NO: own computers and devices are switched off, only guests may come
- (BOOL)ownDevices;
// nil: nobody is invited
- (CrystallLinkInvite *)invite;
// Somebody came or left; on any thread
- (void)viewersChanged;
// Streams until the PC leaves or the game ends; returns what went wrong before it began, or nil
- (NSString *)stream:(NSDictionary *)wish to:(CrystallLinkPeer *)peer;
@end

@interface CrystallLink : NSObject
- (instancetype)initWithHome:(id<CrystallLinkHome>)home;
// The port it listens on (the wished one if it is free), or 0
- (uint16_t)startOnPort:(uint16_t)port;
- (void)stop;
// Somebody who came through the relay. The socket is the link's from now on
- (void)take:(int)socket;
// Ends every connection of this PC, also a stream
- (void)cut:(NSData *)identity;
// Ends every guest's connection, or every other one
- (void)cutGuests:(BOOL)guests;
// Says it to them and ends their connections; a guest cannot come back
- (void)kick:(NSData *)identity;
// Guests, and own devices that show the game: {id, name, guest, since (only while they watch)}
- (NSArray<NSDictionary *> *)viewers;
@end
