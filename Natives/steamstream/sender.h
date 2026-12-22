// Sends the game that runs here to the Steam on the player's PC: what it shows, plays and takes (see sender.m)
#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

typedef struct {
    uint32_t packet;
    uint16_t buttons;
    uint8_t leftTrigger, rightTrigger;
    int16_t lx, ly, rx, ry;
    uint8_t connected, reserved[3];
} SenderPad; // the engine's struct winios_gamepad

// The engine's own functions (any may be missing in an older engine)
typedef struct {
    void (*key)(int virtualKey, int down);
    void (*pointer)(int x, int y, unsigned flags, unsigned data);
    void (*pad)(int index, const SenderPad *pad);
    void (*look)(int out[6]); // x, y, shown, reports, width, height
    void (*tap)(void (*tap)(const float *samples, uint32_t frames, uint32_t channels, uint32_t rate));
} SenderEngine;

@interface CrystallSender : NSObject
// drive: the folder that is C: for the game, where the helper beside Steam leaves its messages
- (instancetype)initWithDrive:(NSURL *)drive engine:(SenderEngine)engine;
// All on the main thread
@property(nonatomic, copy) void (^codeWanted)(void); // a PC shows a code
@property(nonatomic, copy) void (^codeOver)(void);
@property(nonatomic, copy) void (^streaming)(BOOL streaming);
- (void)start;
- (void)stop;
// The code the PC shows; nil: this PC may not
- (void)answerCode:(NSString *)code;
@end

// A picture on its way to the screen: goes into the stream, if there is one (the command buffer has no open encoder)
void SenderPicture(id<MTLCommandBuffer> commands, id<MTLTexture> texture, id layer);
