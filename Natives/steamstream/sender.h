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
    void (*text)(const char *utf8); // only Minecraft Java takes letters
} SenderEngine;

// Where the picture and the sound go. Called on threads of the encoder and the sound; must not wait
typedef struct {
    void *context;
    void (*size)(void *context, int width, int height);
    // H.264 with start codes; a keyframe brings its parameter sets. The time is CACurrentMediaTime's
    void (*video)(void *context, const uint8_t *data, size_t length, bool keyframe, double time);
    void (*audio)(void *context, const uint8_t *data, size_t length); // Opus for Steam, 16-bit stereo at 48 kHz for Crystall's own app
} SenderOut;

typedef struct {
    int width, height, framerate, kilobits;
    bool audio, both; // both: this device plays the sound too
    int anew; // seconds between pictures that stand alone
} SenderWish;

// Without Steam, for Crystall for Windows (CrystallPC.m finds these with dlsym). NULL: the game is streamed already,
// or nothing here can encode. The input is as in windows/Crystall.Link/Pad.cs; Stop returns when nothing is called any more
extern void *CrystallDirectStart(const SenderEngine *engine, const SenderWish *wish, const SenderOut *out);
extern void CrystallDirectInput(void *stream, const uint8_t *data, size_t length);
extern void CrystallDirectStop(void *stream);
// A renderer whose picture is only in memory (Zink) gives it here: RGBA, the top row first. Costs nothing without a stream
extern void CrystallDirectPixels(const void *rgba, int width, int height);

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
