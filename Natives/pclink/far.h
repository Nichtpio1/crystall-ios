// "Let others watch" between two networks. Neither device can call the other one there, so both call Crystall's relay
// (server/relay), which passes on what they say. What they say is the connection of link.m, encrypted from one end to the
// other with the invite code: the relay carries bytes it cannot read. Here it becomes a socket like any other.
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, CrystallFarProblem) { CrystallFarFine, CrystallFarNobody /* nobody is invited with this code, or the player is gone */, CrystallFarServer /* the relay does not answer, or is full for today */ };

// The player's side. Keeps calling until it is stopped
@interface CrystallFar : NSObject
// took: somebody came. The socket is the receiver's to close; any thread
- (instancetype)initWithServer:(NSString *)server secret:(NSData *)secret took:(void (^)(int socket))took;
// Which code leads here; another one takes the place of the last one
@property(atomic, copy) NSString *code;
// Friends elsewhere can come in now
@property(atomic, readonly) BOOL ready;
@property(nonatomic, copy) void (^changed)(void); // any thread
- (void)stop;

// The friend's side; all of it waits. Where the code leads, for as long as the player shares, or nil
+ (NSString *)roomOf:(NSString *)code server:(NSString *)server problem:(CrystallFarProblem *)problem;
// A connected socket, or -1
+ (int)visit:(NSString *)room server:(NSString *)server problem:(CrystallFarProblem *)problem;
+ (NSString *)server; // Crystall's own
@end
