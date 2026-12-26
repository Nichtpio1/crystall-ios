// The whole way but the screen: the helper's files, a picture and sound of a "game", and the receiver at the other end
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#import <VideoToolbox/VideoToolbox.h>
#import "sender.h"
#include "test_host.c"
#include "session/channels/ch_data.h"
#include "session/session_pri.h"

static void AskAgain(IHS_Session *session) {
    IHS_SessionChannel *channel = IHS_SessionChannelForType(session, IHS_SessionChannelTypeDataVideo);
    CHECK(channel);
    IHS_SessionChannelDataLost(channel);
}

typedef void (*TapFunction)(const float *, uint32_t, uint32_t, uint32_t);
static _Atomic(TapFunction) tap;
static atomic_int enginePointer, enginePads;
static void EngineKey(int key, int down) { if (down) keyDown = key; else if (key == keyDown) keyDown = -1; }
static void EnginePointer(int x, int y, unsigned flags, unsigned data) { if (flags == 0x8001) enginePointer = x * 10000 + y; }
static void EnginePad(int index, const SenderPad *pad) { if (pad && index == 0) enginePads = pad->buttons; }
static void EngineLook(int out[6]) { const int is[6] = {100, 50, 1, 3, 2001, 1001}; memcpy(out, is, sizeof(is)); }
static void EngineTap(TapFunction function) { tap = function; }

static NSURL *drive;
static void WriteFeed(uint32_t sequence, uint32_t state) {
    uint8_t feed[280] = "CRSTR001";
    const uint32_t start[3] = {sequence, state, 77};
    const uint64_t game = 1928870;
    const uint32_t numbers[6] = {2, 1, 1600, 1200, 1, 32};
    memcpy(feed + 8, start, 12);
    memcpy(feed + 20, &game, 8);
    memcpy(feed + 28, numbers, 24);
    memset(feed + 52, 1, 3);
    memset(feed + 56, 5, 32);
    CHECK([[NSData dataWithBytes:feed length:280] writeToURL:[drive URLByAppendingPathComponent:@"crystall-stream.bin"] atomically:YES]);
}

// As the helper takes it
static uint32_t ReadCommand(uint32_t *a, uint32_t *b, char text[16]) {
    NSURL *file = [drive URLByAppendingPathComponent:@"crystall-stream-cmd.bin"];
    NSData *data = nil;
    for (int i = 0; i < 500 && !data; i++) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        data = [NSData dataWithContentsOfURL:file];
    }
    CHECK(data.length == 40 && memcmp(data.bytes, "CRSCM001", 8) == 0);
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    const uint32_t *numbers = (const void *) ((const char *) data.bytes + 8);
    if (a) *a = numbers[2];
    if (b) *b = numbers[3];
    if (text) memcpy(text, (const char *) data.bytes + 24, 16);
    return numbers[1];
}

static int red[2], blue[2]; // at the top and at the bottom
static void Decoded(void *c, void *f, OSStatus status, VTDecodeInfoFlags flags, CVImageBufferRef image, CMTime t, CMTime d) {
    CHECK(status == noErr && image);
    CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
    const uint8_t *p = CVPixelBufferGetBaseAddress(image);
    size_t row = CVPixelBufferGetBytesPerRow(image), high = CVPixelBufferGetHeight(image);
    for (int i = 0; i < 2; i++) {
        const uint8_t *pixel = p + row * (high * (size_t) (1 + 2 * i) / 4) + 4 * 400;
        blue[i] = pixel[0];
        red[i] = pixel[2];
    }
    CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
}

// The first picture as a decoder needs it: parameter sets, then the picture
static void DecodePicture(const uint8_t *data, size_t length) {
    const uint8_t *units[16];
    size_t sizes[16];
    int count = 0;
    for (size_t i = 0; i + 4 < length && count < 16; i++) {
        if (memcmp(data + i, "\0\0\0\1", 4) != 0) continue;
        if (count) sizes[count - 1] = (size_t) (data + i - units[count - 1]);
        units[count++] = data + i + 4;
        i += 3;
    }
    CHECK(count >= 3);
    sizes[count - 1] = (size_t) (data + length - units[count - 1]);
    CHECK((units[0][0] & 31) == 7 && (units[1][0] & 31) == 8);
    CMVideoFormatDescriptionRef format;
    CHECK(CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, units, sizes, 4, &format) == noErr);
    NSMutableData *body = [NSMutableData new];
    for (int i = 2; i < count; i++) {
        uint32_t size = CFSwapInt32HostToBig((uint32_t) sizes[i]);
        [body appendBytes:&size length:4];
        [body appendBytes:units[i] length:sizes[i]];
    }
    CMBlockBufferRef block;
    CHECK(CMBlockBufferCreateWithMemoryBlock(NULL, body.mutableBytes, body.length, kCFAllocatorNull, NULL, 0, body.length, 0, &block) == noErr);
    CMSampleBufferRef sample;
    size_t size = body.length;
    CHECK(CMSampleBufferCreateReady(NULL, block, format, 1, 0, NULL, 1, &size, &sample) == noErr);
    VTDecompressionOutputCallbackRecord callback = {Decoded, NULL};
    VTDecompressionSessionRef session;
    NSDictionary *pixels = @{(id) kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)};
    CHECK(VTDecompressionSessionCreate(NULL, format, NULL, (__bridge CFDictionaryRef) pixels, &callback, &session) == noErr);
    CHECK(VTDecompressionSessionDecodeFrame(session, sample, 0, NULL, NULL) == noErr);
    VTDecompressionSessionWaitForAsynchronousFrames(session);
    VTDecompressionSessionInvalidate(session);
    CFRelease(session);
    CFRelease(sample);
    CFRelease(block);
    CFRelease(format);
}

static void Show(id<MTLCommandQueue> queue, id<MTLTexture> texture, id layer) {
    id<MTLCommandBuffer> commands = [queue commandBuffer];
    SenderPicture(commands, texture, layer);
    [commands commit];
}

void TestSender(void) { @autoreleasepool {
    drive = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:drive withIntermediateDirectories:YES attributes:nil error:nil]);
    SenderEngine engine = {EngineKey, EnginePointer, EnginePad, EngineLook, EngineTap};
    CrystallSender *sender = [[CrystallSender alloc] initWithDrive:drive engine:engine];
    __block int asked = 0, over = 0, streaming = -1;
    sender.codeWanted = ^{ asked++; };
    sender.codeOver = ^{ over++; };
    sender.streaming = ^(BOOL is) { streaming = is; };
    [sender start];
    WriteFeed(1, 1);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    CHECK(!asked);
    WriteFeed(2, 2);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    CHECK(asked == 1);
    [sender answerCode:@"0471"];
    char text[16];
    CHECK(ReadCommand(NULL, NULL, text) == 1 && strcmp(text, "0471") == 0);

    WriteFeed(3, 3);
    uint32_t session = 0, port = 0;
    CHECK(ReadCommand(&session, &port, NULL) == 3 && session == 77 && port > 1023);
    started = connected = disconnected = finalized = videoStarted = audioStarted = pictures = sounds = keyDown = 0;
    picture = sound = NULL;
    uint8_t key[32];
    memset(key, 5, 32);
    IHS_Session *receiver = Receiver(key, (int) port);
    CHECK(IHS_SessionConnect(receiver));
    CHECK(ReadCommand(&session, NULL, NULL) == 4 && session == 77);
    WAIT(connected && tap);

    // Red above blue, 3200 x 1800: the PC wants 1600 at most
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    CHECK(device);
    id<MTLCommandQueue> queue = [device newCommandQueue];
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:3200 height:1800 mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    NSMutableData *pixels = [NSMutableData dataWithLength:3200 * 1800 * 4];
    uint32_t *p = pixels.mutableBytes;
    for (int i = 0; i < 3200 * 1800; i++) p[i] = i < 3200 * 900 ? 0xffff0000 : 0xff0000ff;
    [texture replaceRegion:MTLRegionMake2D(0, 0, 3200, 1800) mipmapLevel:0 withBytes:p bytesPerRow:3200 * 4];
    descriptor.width = descriptor.height = 64;
    id<MTLTexture> small = [device newTextureWithDescriptor:descriptor];
    NSObject *game = [NSObject new], *window = [NSObject new];

    float wave[480 * 2];
    for (int round = 0, at = 0; round < 100; round++) {
        Show(queue, texture, game);
        Show(queue, small, window);
        for (int i = 0; i < 480; i++, at++) wave[i * 2] = wave[i * 2 + 1] = 0.5f * sinf((float) at * 440 * 2 * (float) M_PI / 48000);
        TapFunction play = tap;
        play(wave, 480, 2, 48000);
        CHECK(wave[100] == 0 && wave[959] == 0);
        usleep(10000);
    }
    WAIT(audioStarted);
    usleep(300000);
    printf("%d pictures of %d x %d, the last %zu bytes; %d pieces of sound\n", (int) pictures, width, height, pictureLength, (int) sounds);
    CHECK(width == 1600 && height == 900 && pictures > 20 && sounds > 40);

    // A new start when the PC asks for one, and it shows what was here
    pictureKey = 0;
    AskAgain(receiver);
    for (int i = 0; i < 100 && !pictureKey; i++) {
        Show(queue, texture, game);
        for (int j = 0; j < 20 && !pictureKey; j++) usleep(2000);
    }
    CHECK(pictureKey);
    usleep(100000);
    CHECK(pictureKey); // nothing came after it
    DecodePicture(picture, pictureLength);
    printf("above: red %d blue %d; below: red %d blue %d\n", red[0], blue[0], red[1], blue[1]);
    CHECK(red[0] > 200 && blue[0] < 60 && red[1] < 60 && blue[1] > 200);

    // A renderer that draws into memory (Zink): blue above red, once the other one stands still
    uint8_t *memory = pixels.mutableBytes;
    for (int i = 0; i < 3200 * 1800; i++) {
        memory[i * 4] = i < 3200 * 900 ? 0 : 255;
        memory[i * 4 + 1] = memory[i * 4 + 3] = 0;
        memory[i * 4 + 2] = i < 3200 * 900 ? 255 : 0;
    }
    usleep(1100000);
    CrystallDirectPixels(memory, 3200, 1800);
    usleep(300000);
    pictureKey = 0;
    AskAgain(receiver);
    for (int i = 0; i < 100 && !pictureKey; i++) {
        CrystallDirectPixels(memory, 3200, 1800);
        for (int j = 0; j < 20 && !pictureKey; j++) usleep(2000);
    }
    CHECK(pictureKey);
    usleep(100000);
    DecodePicture(picture, pictureLength);
    printf("from memory, above: red %d blue %d; below: red %d blue %d\n", red[0], blue[0], red[1], blue[1]);
    CHECK(red[0] < 60 && blue[0] > 200 && red[1] > 200 && blue[1] < 60);

    // What the PC's player does reaches the engine
    CHECK(IHS_SessionSendKeyDown(receiver, 0x1a) && IHS_SessionSendMousePosition(receiver, 0.5f, 0.25f));
    WAIT(keyDown == 'W' && enginePointer == 1000 * 10000 + 250);

    // The hook where pictures go to the screen, if this Mac gives a drawable
    CAMetalLayer *layer = [CAMetalLayer layer];
    layer.device = device;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm_sRGB;
    layer.framebufferOnly = YES;
    layer.drawableSize = CGSizeMake(3840, 2160);
    int before = pictures;
    int shown = 0;
    // At least each way of showing twice; a busy Mac gets more time until the first one arrives
    for (int i = 0; i < 6 || (i < 60 && pictures == before); i++) @autoreleasepool {
        id<CAMetalDrawable> drawable = [layer nextDrawable];
        if (!drawable) break;
        shown++;
        id<MTLCommandBuffer> commands = [queue commandBuffer];
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor new];
        pass.colorAttachments[0].texture = drawable.texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        [[commands renderCommandEncoderWithDescriptor:pass] endEncoding];
        if (i % 3 == 0) [commands presentDrawable:drawable];
        else if (i % 3 == 1) [commands presentDrawable:drawable atTime:0];
        else [commands presentDrawable:drawable afterMinimumDuration:0.001];
        [commands commit];
        usleep(40000);
    }
    for (int i = 0; i < 300 && shown > 1 && pictures == before; i++) usleep(10000);
    bool sent = !shown || (!layer.framebufferOnly && (shown == 1 || pictures > before)); // the first one only opens the layer
    printf("%s%d drawables shown, %d of them sent, readable %d\n", sent ? "" : "FAILED: ", shown, pictures - before, !layer.framebufferOnly);
    CHECK(sent);

    // The game ends: so does the stream
    [NSFileManager.defaultManager removeItemAtURL:[drive URLByAppendingPathComponent:@"crystall-stream.bin"] error:nil];
    CHECK(ReadCommand(&session, NULL, NULL) == 5 && session == 77);
    CHECK(ReadCommand(&session, NULL, NULL) == 6 && session == 77);
    WAIT(disconnected);
    CHECK(keyDown == -1); // still held on the PC: let go here
    CHECK(!tap && streaming == 0 && over == 0 && (!shown || layer.framebufferOnly));
    Finish(receiver);
    [sender stop];
    [NSFileManager.defaultManager removeItemAtURL:drive error:nil];
    free(picture);
    free(sound);
    printf("The iPad's side passed\n");
} }
