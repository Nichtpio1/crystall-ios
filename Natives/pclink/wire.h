// A game that runs on another iPhone or iPad: CrystallWatch.m opens the connection, steamstream/CrystallStream.m shows it
#pragma once
#import <Foundation/Foundation.h>

@protocol CrystallWire <NSObject>
// Minecraft Java: takes keys, a mouse and letters, but no gamepad
@property(nonatomic, readonly) BOOL java;
// Came with an invitation: sees and hears the game, and has no controls
@property(nonatomic, readonly) BOOL guest;
// The blocks are called on threads of the connection; `over` once at the end, with what went wrong or nil.
// Can be opened again after that
- (void)openWith:(NSDictionary *)wish picture:(void (^)(const uint8_t *data, size_t length))picture sound:(void (^)(const uint8_t *data, size_t length))sound
         pointer:(void (^)(BOOL shown, float x, float y))pointer over:(void (^)(NSString *why))over;
// As in windows/Crystall.Link/Pad.cs; does not wait
- (void)input:(const uint8_t *)bytes length:(size_t)length;
- (void)close;
@end
