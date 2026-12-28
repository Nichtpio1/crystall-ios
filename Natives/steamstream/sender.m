// The game that runs here on the Steam of the player's PC. The game itself does not change: the picture is copied as it
// goes to the screen, the sound where the engine has mixed it, and what the PC's player does goes in where the engine
// takes this device's keys. Steam's side (the pairing code, start and end) is a helper's in Windows
// (github.com/Nichtpio1/bcd-dock, src/remote_play.h), which exchanges two small files with this.
#import "sender.h"
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#import <VideoToolbox/VideoToolbox.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>
#import "host.h"

#pragma mark - The picture

@interface SenderVideo : NSObject
@end

@implementation SenderVideo {
    SenderOut _out;
    int _maxWidth, _maxHeight, _framerate, _kilobits, _anew;
    os_unfair_lock _lock;
    BOOL _over;
    id<MTLDevice> _device;
    id<MTLLibrary> _library;
    NSMutableDictionary<NSNumber *, id<MTLRenderPipelineState>> *_pipelines;
    CVMetalTextureCacheRef _cache;
    CVPixelBufferPoolRef _pool;
    VTCompressionSessionRef _encoder;
    size_t _width, _height;
    int _underway;
    double _next, _seen, _lastKey, _wantedKey;
    NSUInteger _area;
    __weak id _layer;
    NSHashTable *_opened;
    // Pictures from memory: one more than can be underway, so none is written while it is read
    id<MTLCommandQueue> _queue;
    id<MTLTexture> _memory[4];
    int _turn;
}

static NSString *const shader = @"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct V { float4 at [[position]]; float2 uv; };\n"
"vertex V v(uint i [[vertex_id]]) { float2 p = float2(i == 1 ? 3 : -1, i == 2 ? -3 : 1); return {float4(p, 0, 1), float2(p.x + 1, 1 - p.y) / 2}; }\n"
"fragment float4 f(V in [[stage_in]], texture2d<float> t [[texture(0)]]) {\n"
"    constexpr sampler s(filter::linear); return float4(saturate(t.sample(s, in.uv).rgb), 1); }\n";

// most: kilobits a second; anew: seconds between pictures that stand alone
- (instancetype)initWithOut:(SenderOut)out wish:(HostWish)wish width:(int)width height:(int)height most:(int)most anew:(int)anew {
    self = [super init];
    _out = out;
    _anew = anew;
    _lock = OS_UNFAIR_LOCK_INIT;
    // Up to 1920 x 1200: more costs the game speed and Wi-Fi reliability
    _maxWidth = MIN(MIN(wish.width >= 320 ? wish.width : 1920, width >= 320 ? width : 1920), 1920);
    _maxHeight = MIN(MIN(wish.height >= 200 ? wish.height : 1200, height >= 200 ? height : 1200), 1200);
    _framerate = MIN(wish.framerate >= 24 ? wish.framerate : 60, 60);
    _kilobits = MIN(wish.kilobits >= 1000 ? wish.kilobits : 15000, most);
    _device = MTLCreateSystemDefaultDevice();
    _library = [_device newLibraryWithSource:shader options:nil error:nil];
    _pipelines = [NSMutableDictionary new];
    _opened = [NSHashTable weakObjectsHashTable];
    if (!_library || CVMetalTextureCacheCreate(NULL, NULL, _device, NULL, &_cache) != kCVReturnSuccess) return nil;
    return self;
}

- (void)dealloc {
    if (_encoder) CFRelease(_encoder);
    if (_pool) CVPixelBufferPoolRelease(_pool);
    if (_cache) CFRelease(_cache);
}

static void AppendUnit(NSMutableData *out, const uint8_t *unit, size_t length) {
    static const uint8_t start[4] = {0, 0, 0, 1};
    [out appendBytes:start length:4];
    [out appendBytes:unit length:length];
}

// VideoToolbox has lengths before the units and the parameter sets beside them, a stream has start codes and all of it
static void Encoded(void *context, void *frame, OSStatus status, VTEncodeInfoFlags flags, CMSampleBufferRef sample) {
    if (status != noErr || !sample || !CMSampleBufferDataIsReady(sample)) return;
    CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, false);
    BOOL key = !attachments || !CFArrayGetCount(attachments)
        || !CFDictionaryContainsKey(CFArrayGetValueAtIndex(attachments, 0), kCMSampleAttachmentKey_NotSync);
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
    size_t length = block ? CMBlockBufferGetDataLength(block) : 0;
    if (!length) return;
    NSMutableData *data = [NSMutableData dataWithLength:length], *out = [NSMutableData dataWithCapacity:length + 256];
    if (CMBlockBufferCopyDataBytes(block, 0, length, data.mutableBytes) != noErr) return;
    CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(sample);
    size_t sets = 0;
    int prefix = 4;
    const uint8_t *set;
    size_t size;
    if (CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, 0, &set, &size, &sets, &prefix) != noErr) return;
    for (size_t i = 0; key && i < sets; i++) {
        if (CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, i, &set, &size, NULL, NULL) == noErr) AppendUnit(out, set, size);
    }
    const uint8_t *p = data.bytes;
    for (size_t at = 0; at + (size_t) prefix <= length;) {
        size_t unit = 0;
        for (int i = 0; i < prefix; i++) unit = unit << 8 | p[at + (size_t) i];
        at += (size_t) prefix;
        if (unit > length - at) return;
        AppendUnit(out, p + at, unit);
        at += unit;
    }
    const SenderOut *to = context;
    to->video(to->context, out.bytes, out.length, key, CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)));
}

// With the lock
- (BOOL)prepareFor:(id<MTLTexture>)texture {
    if (_encoder) return YES;
    double scale = MIN(1.0, MIN((double) _maxWidth / texture.width, (double) _maxHeight / texture.height));
    size_t width = MAX((size_t) (texture.width * scale + 0.5) & ~(size_t) 1, 16), height = MAX((size_t) (texture.height * scale + 0.5) & ~(size_t) 1, 16);
    NSDictionary *pixels = @{
        (id) kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA), (id) kCVPixelBufferWidthKey: @(width),
        (id) kCVPixelBufferHeightKey: @(height), (id) kCVPixelBufferIOSurfacePropertiesKey: @{}, (id) kCVPixelBufferMetalCompatibilityKey: @YES,
    };
    if (!_pool && CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef) pixels, &_pool) != kCVReturnSuccess) return NO;
    NSDictionary *low = @{};
    if (@available(iOS 14.5, macOS 11.3, *)) low = @{(id) kVTVideoEncoderSpecification_EnableLowLatencyRateControl: @YES};
    for (NSDictionary *specification in @[low, @{}]) {
        if (VTCompressionSessionCreate(NULL, (int32_t) width, (int32_t) height, kCMVideoCodecType_H264, (__bridge CFDictionaryRef) specification,
                                       (__bridge CFDictionaryRef) pixels, NULL, Encoded, &_out, &_encoder) == noErr) break;
        _encoder = NULL;
    }
    if (!_encoder) return NO;
    NSDictionary *settings = @{
        (id) kVTCompressionPropertyKey_RealTime: @YES, (id) kVTCompressionPropertyKey_AllowFrameReordering: @NO, (id) kVTCompressionPropertyKey_MaxFrameDelayCount: @0,
        (id) kVTCompressionPropertyKey_ProfileLevel: (id) kVTProfileLevel_H264_High_AutoLevel,
        (id) kVTCompressionPropertyKey_AverageBitRate: @(_kilobits * 1000), (id) kVTCompressionPropertyKey_ExpectedFrameRate: @(_framerate),
        (id) kVTCompressionPropertyKey_MaxKeyFrameInterval: @(_framerate * _anew),
        (id) kVTCompressionPropertyKey_ColorPrimaries: (id) kCVImageBufferColorPrimaries_ITU_R_709_2,
        (id) kVTCompressionPropertyKey_TransferFunction: (id) kCVImageBufferTransferFunction_ITU_R_709_2,
        (id) kVTCompressionPropertyKey_YCbCrMatrix: (id) kCVImageBufferYCbCrMatrix_ITU_R_709_2,
    };
    // One by one: an encoder that lacks one of them takes the others
    [settings enumerateKeysAndObjectsUsingBlock:^(NSString *name, id value, BOOL *stop) {
        VTSessionSetProperty(self->_encoder, (__bridge CFStringRef) name, (__bridge CFTypeRef) value);
    }];
    VTCompressionSessionPrepareToEncodeFrames(_encoder);
    _width = width;
    _height = height;
    _out.size(_out.context, (int) width, (int) height);
    return YES;
}

- (id<MTLRenderPipelineState>)pipeline:(MTLPixelFormat)format {
    id<MTLRenderPipelineState> state = _pipelines[@(format)];
    if (state) return state;
    MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction = [_library newFunctionWithName:@"v"];
    descriptor.fragmentFunction = [_library newFunctionWithName:@"f"];
    descriptor.colorAttachments[0].pixelFormat = format;
    state = [_device newRenderPipelineStateWithDescriptor:descriptor error:nil];
    if (state) _pipelines[@(format)] = state;
    return state;
}

- (void)picture:(id<MTLTexture>)texture commands:(id<MTLCommandBuffer>)commands layer:(id)layer {
    if (!texture || texture.device != _device || texture.textureType != MTLTextureType2D) return;
    double now = CACurrentMediaTime();
    os_unfair_lock_lock(&_lock);
    // Every Windows program shows its windows this way, Steam's too: the largest that still moves is the game
    NSUInteger area = texture.width * texture.height;
    BOOL chosen = !_over && (layer == _layer || area > _area || now - _seen > 1);
    if (chosen) {
        _layer = layer;
        _area = area;
        _seen = now;
        if (texture.framebufferOnly) {
            // Its next pictures can be read
            chosen = NO;
            if ([layer isKindOfClass:CAMetalLayer.class]) {
                [_opened addObject:layer];
                ((CAMetalLayer *) layer).framebufferOnly = NO;
            }
        }
    }
    if (chosen && (now < _next - 0.003 || _underway >= 3)) chosen = NO;
    if (chosen) {
        _next = MAX(now, _next + 1.0 / _framerate);
        chosen = [self prepareFor:texture];
    }
    CVPixelBufferRef buffer = NULL;
    if (chosen && CVPixelBufferPoolCreatePixelBuffer(NULL, _pool, &buffer) != kCVReturnSuccess) chosen = NO;
    size_t width = _width, height = _height;
    MTLPixelFormat from = texture.pixelFormat;
    BOOL curved = from == MTLPixelFormatBGRA8Unorm_sRGB || from == MTLPixelFormatRGBA8Unorm_sRGB;
#if TARGET_OS_IPHONE
    curved = curved || from == MTLPixelFormatBGR10_XR_sRGB || from == MTLPixelFormatBGRA10_XR_sRGB;
#endif
    MTLPixelFormat format = curved ? MTLPixelFormatBGRA8Unorm_sRGB : MTLPixelFormatBGRA8Unorm;
    CVMetalTextureRef surface = NULL;
    id<MTLRenderPipelineState> pipeline = chosen ? [self pipeline:format] : nil;
    if (chosen) {
        CVMetalTextureCacheCreateTextureFromImage(NULL, _cache, buffer, NULL, format, width, height, 0, &surface);
        chosen = surface && pipeline;
    }
    if (chosen) _underway++;
    os_unfair_lock_unlock(&_lock);
    if (!chosen) {
        if (surface) CFRelease(surface);
        if (buffer) CVPixelBufferRelease(buffer);
        return;
    }

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor new];
    pass.colorAttachments[0].texture = CVMetalTextureGetTexture(surface);
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1);
    id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
    // The whole picture; with edges if the game changed its shape
    double scale = MIN((double) width / texture.width, (double) height / texture.height);
    double w = texture.width * scale, h = texture.height * scale;
    if (width - w < 2) w = width;
    if (height - h < 2) h = height;
    [encoder setViewport:(MTLViewport) {(width - w) / 2, (height - h) / 2, w, h, 0, 1}];
    [encoder setRenderPipelineState:pipeline];
    [encoder setFragmentTexture:texture atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [commands addCompletedHandler:^(id<MTLCommandBuffer> done) {
        CFRelease(surface);
        [self encode:buffer at:now failed:done.status == MTLCommandBufferStatusError];
        CVPixelBufferRelease(buffer);
    }];
}

// Always on the thread that draws
- (void)pixels:(const void *)rgba width:(NSUInteger)width height:(NSUInteger)height {
    os_unfair_lock_lock(&_lock);
    BOOL wanted = !_over && _underway < 3 && CACurrentMediaTime() >= _next - 0.003;
    os_unfair_lock_unlock(&_lock);
    if (!wanted) return;
    if (!_queue) _queue = [_device newCommandQueue];
    int turn = _turn++ % 4;
    id<MTLTexture> texture = _memory[turn];
    if (texture.width != width || texture.height != height) {
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:width height:height mipmapped:NO];
        descriptor.usage = MTLTextureUsageShaderRead;
        texture = _memory[turn] = [_device newTextureWithDescriptor:descriptor];
    }
    id<MTLCommandBuffer> commands = [_queue commandBuffer];
    if (!texture || !commands) return;
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:rgba bytesPerRow:width * 4];
    [self picture:texture commands:commands layer:_queue];
    [commands commit];
}

- (void)encode:(CVPixelBufferRef)buffer at:(double)time failed:(BOOL)failed {
    os_unfair_lock_lock(&_lock);
    _underway--;
    VTCompressionSessionRef encoder = _over || failed || !_encoder ? NULL : (VTCompressionSessionRef) CFRetain(_encoder);
    // One new start answers every request of a quarter of a second
    BOOL key = encoder && _wantedKey > _lastKey && time - _lastKey > 0.25;
    if (key) _lastKey = CACurrentMediaTime();
    os_unfair_lock_unlock(&_lock);
    if (!encoder) return;
    NSDictionary *options = key ? @{(id) kVTEncodeFrameOptionKey_ForceKeyFrame: @YES} : nil;
    VTCompressionSessionEncodeFrame(encoder, buffer, CMTimeMakeWithSeconds(time, 90000), kCMTimeInvalid, (__bridge CFDictionaryRef) options, NULL, NULL);
    CFRelease(encoder);
}

// What the network takes right now
- (void)kilobits:(int)kilobits {
    os_unfair_lock_lock(&_lock);
    _kilobits = kilobits;
    VTCompressionSessionRef encoder = _encoder ? (VTCompressionSessionRef) CFRetain(_encoder) : NULL;
    os_unfair_lock_unlock(&_lock);
    if (!encoder) return;
    VTSessionSetProperty(encoder, kVTCompressionPropertyKey_AverageBitRate, (__bridge CFTypeRef) @(kilobits * 1000));
    CFRelease(encoder);
}

- (void)keyframe {
    os_unfair_lock_lock(&_lock);
    _wantedKey = CACurrentMediaTime();
    os_unfair_lock_unlock(&_lock);
}

// After this nothing of it uses the host any more
- (void)finish {
    os_unfair_lock_lock(&_lock);
    _over = YES;
    VTCompressionSessionRef encoder = _encoder;
    _encoder = NULL;
    NSArray *layers = _opened.allObjects;
    os_unfair_lock_unlock(&_lock);
    if (encoder) {
        VTCompressionSessionCompleteFrames(encoder, kCMTimeInvalid);
        VTCompressionSessionInvalidate(encoder);
        CFRelease(encoder);
    }
    for (CAMetalLayer *layer in layers) layer.framebufferOnly = YES;
}

@end

static os_unfair_lock videoLock = OS_UNFAIR_LOCK_INIT;
static SenderVideo *video;
static atomic_bool videoWanted;
static atomic_bool taken; // one stream at a time, through Steam or without it

void SenderPicture(id<MTLCommandBuffer> commands, id<MTLTexture> texture, id layer) {
    if (!atomic_load_explicit(&videoWanted, memory_order_relaxed)) return;
    os_unfair_lock_lock(&videoLock);
    SenderVideo *now = video;
    os_unfair_lock_unlock(&videoLock);
    [now picture:texture commands:commands layer:layer];
}

__attribute__((visibility("default"))) void CrystallDirectPixels(const void *rgba, int width, int height) {
    if (!atomic_load_explicit(&videoWanted, memory_order_relaxed) || !rgba || width < 16 || height < 16) return;
    os_unfair_lock_lock(&videoLock);
    SenderVideo *now = video;
    os_unfair_lock_unlock(&videoLock);
    @autoreleasepool { [now pixels:rgba width:(NSUInteger) width height:(NSUInteger) height]; }
}

static void SetVideo(SenderVideo *next) {
    os_unfair_lock_lock(&videoLock);
    SenderVideo *before = video;
    video = next;
    videoWanted = next != nil;
    os_unfair_lock_unlock(&videoLock);
    [before finish];
}

#pragma mark - Where pictures go to the screen

static _Thread_local int presenting; // one way of presenting may use another

static void Shown(id commands, id<CAMetalDrawable> drawable) {
    if (presenting++ == 0 && videoWanted && [drawable respondsToSelector:@selector(texture)]) SenderPicture(commands, drawable.texture, drawable.layer);
}

static void (*presentNow)(id, SEL, id);
static void (*presentAt)(id, SEL, id, CFTimeInterval);
static void (*presentAfter)(id, SEL, id, CFTimeInterval);
static void PresentNow(id s, SEL c, id d) { Shown(s, d); presentNow(s, c, d); presenting--; }
static void PresentAt(id s, SEL c, id d, CFTimeInterval t) { Shown(s, d); presentAt(s, c, d, t); presenting--; }
static void PresentAfter(id s, SEL c, id d, CFTimeInterval t) { Shown(s, d); presentAfter(s, c, d, t); presenting--; }

static void WatchPictures(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class class = object_getClass([[MTLCreateSystemDefaultDevice() newCommandQueue] commandBuffer]);
        Method now = class_getInstanceMethod(class, @selector(presentDrawable:));
        Method at = class_getInstanceMethod(class, @selector(presentDrawable:atTime:));
        Method after = class_getInstanceMethod(class, @selector(presentDrawable:afterMinimumDuration:));
        if (!now || !at || !after) return;
        // The originals first: another thread may present in between
        presentNow = (void *) method_getImplementation(now);
        presentAt = (void *) method_getImplementation(at);
        presentAfter = (void *) method_getImplementation(after);
        method_setImplementation(now, (IMP) PresentNow);
        method_setImplementation(at, (IMP) PresentAt);
        method_setImplementation(after, (IMP) PresentAfter);
    });
}

#pragma mark - The sound

enum { RING = 1 << 16 }; // stereo frames, more than a second
static float ring[RING][2];
static atomic_uint_fast64_t ringEnd;
static atomic_uint ringRate;
static atomic_bool ringAloud; // this device plays it too

// The engine's sound thread: no waiting, no memory. The PC plays it, so this device is quiet, as with Steam on a PC
static void Tap(const float *samples, uint32_t frames, uint32_t channels, uint32_t rate) {
    if (!channels) return;
    uint64_t end = atomic_load_explicit(&ringEnd, memory_order_relaxed);
    for (uint32_t i = 0; i < frames; i++) {
        float *to = ring[(end + i) % RING];
        to[0] = samples[i * channels];
        to[1] = samples[i * channels + (channels > 1)];
    }
    atomic_store_explicit(&ringRate, rate, memory_order_relaxed);
    atomic_store_explicit(&ringEnd, end + frames, memory_order_release);
    if (!ringAloud) memset((float *) samples, 0, sizeof(float) * frames * channels);
}

@interface SenderAudio : NSObject
@end

@implementation SenderAudio {
    Host *_host;
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    AudioConverterRef _converter;
    uint32_t _rate, _packet;
    uint64_t _at;
    float _chunk[4096][2];
}

- (instancetype)initWithHost:(Host *)host {
    self = [super init];
    _host = host;
    _at = ringEnd;
    _queue = dispatch_queue_create("crystall.stream.sound", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_timer, DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    __weak SenderAudio *weak = self;
    dispatch_source_set_event_handler(_timer, ^{ [weak send]; });
    HostStartAudio(host, 48000, 2);
    dispatch_resume(_timer);
    return self;
}

- (void)dealloc { if (_converter) AudioConverterDispose(_converter); }

enum { NOTHING_YET = 'none' };

static OSStatus Fill(AudioConverterRef converter, UInt32 *packets, AudioBufferList *data, AudioStreamPacketDescription **descriptions, void *context) {
    SenderAudio *self = (__bridge SenderAudio *) context;
    uint64_t have = atomic_load_explicit(&ringEnd, memory_order_acquire) - self->_at;
    UInt32 count = (UInt32) MIN(MIN((uint64_t) *packets, have), 4096);
    for (UInt32 i = 0; i < count; i++) memcpy(self->_chunk[i], ring[(self->_at + i) % RING], sizeof(ring[0]));
    self->_at += count;
    *packets = count;
    data->mBuffers[0] = (AudioBuffer) {2, count * 8, self->_chunk};
    return count ? noErr : NOTHING_YET;
}

- (BOOL)prepare:(uint32_t)rate {
    if (_converter && _rate == rate) return YES;
    if (_converter) AudioConverterDispose(_converter);
    _converter = NULL;
    AudioStreamBasicDescription from = {.mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32};
    for (uint32_t frames = 480; frames <= 960 && !_converter; frames *= 2) {
        AudioStreamBasicDescription to = {.mSampleRate = 48000, .mFormatID = kAudioFormatOpus, .mFramesPerPacket = frames, .mChannelsPerFrame = 2};
        if (AudioConverterNew(&from, &to, &_converter) != noErr) _converter = NULL;
        _packet = frames;
    }
    if (!_converter) return NO;
    UInt32 bits = 160000;
    AudioConverterSetProperty(_converter, kAudioConverterEncodeBitRate, sizeof(bits), &bits);
    _rate = rate;
    return YES;
}

- (void)send {
    uint32_t rate = ringRate;
    uint64_t end = atomic_load_explicit(&ringEnd, memory_order_acquire);
    if (!rate || end == _at || ![self prepare:rate]) return;
    // Behind by more than a tenth of a second (this app was held up): go on with what plays now
    if (end - _at > rate / 10) _at = end - rate / 50;
    uint32_t need = _packet * rate / 48000 + 1;
    while (atomic_load_explicit(&ringEnd, memory_order_acquire) - _at >= need) {
        uint8_t bytes[1500];
        AudioBufferList out = {1, {{2, sizeof(bytes), bytes}}};
        AudioStreamPacketDescription description = {0};
        UInt32 count = 1;
        OSStatus status = AudioConverterFillComplexBuffer(_converter, Fill, (__bridge void *) self, &count, &out, &description);
        if (count == 1) {
            UInt32 length = description.mDataByteSize ?: out.mBuffers[0].mDataByteSize;
            if (length <= sizeof(bytes)) HostSendAudio(_host, bytes + description.mStartOffset, length);
        }
        if (status != noErr && status != NOTHING_YET) {
            AudioConverterReset(_converter);
            return;
        }
    }
}

- (void)finish {
    dispatch_source_cancel(_timer);
    dispatch_sync(_queue, ^{});
}

@end

#pragma mark - Steam's side

// As in bcd-dock's src/remote_play.h
enum { READY = 1, CODE = 2, START = 3, STOPPED = 4 };
enum { ALLOW = 1, REFUSE = 2, PORT = 3, CAME = 4, LEFT = 5, SHUT = 6 };
typedef struct __attribute__((packed)) {
    char magic[8];
    uint32_t sequence, state, session;
    uint64_t game;
    uint32_t channels, gamepads, width, height, transport, keySize;
    uint8_t video, audio, input, restricted;
    uint8_t key[32];
    char address[64], device[128];
} Feed;
typedef struct __attribute__((packed)) {
    char magic[8];
    uint32_t sequence, op, a, b;
    char text[16];
} Command;
_Static_assert(sizeof(Feed) == 280 && sizeof(Command) == 40, "");

static void HostSize(void *host, int width, int height) { HostStartVideo(host, width, height); }
static void HostVideo(void *host, const uint8_t *data, size_t length, bool keyframe, double time) { HostSendVideo(host, data, length, keyframe); }

static void Started(void *context, const HostWish *wish);
static void Keyframe(void *context);
static void Key(void *context, int key, bool down);
static void Place(void *context, float x, float y);
static void Move(void *context, int dx, int dy);
static void Mouse(void *context, unsigned flags, int data);
static void Pad(void *context, int index, const HostPad *pad);
static void Ended(void *context);

@implementation CrystallSender {
    @package
    NSURL *_feedFile, *_commandFile;
    SenderEngine _engine;
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    NSData *_last;
    NSMutableArray<NSData *> *_commands;
    uint32_t _sequence, _session;
    Host *_host;
    Feed _start;
    SenderVideo *_video;
    SenderAudio *_audio;
    BOOL _asking;
    BOOL _keys[256]; // held on the PC; only for the host's thread, and for endStream after that thread is over
    unsigned _buttons;
}

- (instancetype)initWithDrive:(NSURL *)drive engine:(SenderEngine)engine {
    self = [super init];
    _feedFile = [drive URLByAppendingPathComponent:@"crystall-stream.bin"];
    _commandFile = [drive URLByAppendingPathComponent:@"crystall-stream-cmd.bin"];
    _engine = engine;
    _queue = dispatch_queue_create("crystall.stream", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INITIATED, 0));
    _commands = [NSMutableArray new];
    _sequence = arc4random() | 1;
    return self;
}

- (void)start {
    dispatch_async(_queue, ^{
        if (self->_timer) return;
        // What an earlier run left is not for this one
        [NSFileManager.defaultManager removeItemAtURL:self->_feedFile error:nil];
        [NSFileManager.defaultManager removeItemAtURL:self->_commandFile error:nil];
        self->_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self->_queue);
        dispatch_source_set_timer(self->_timer, DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC, 20 * NSEC_PER_MSEC);
        __weak CrystallSender *weak = self;
        dispatch_source_set_event_handler(self->_timer, ^{ [weak look]; });
        dispatch_resume(self->_timer);
    });
}

- (void)stop {
    dispatch_sync(_queue, ^{
        if (!self->_timer) return;
        dispatch_source_cancel(self->_timer);
        self->_timer = nil;
        [self endStream];
        self->_last = nil;
    });
}

- (void)answerCode:(NSString *)code {
    dispatch_async(_queue, ^{
        self->_asking = NO;
        [self tell:code ? ALLOW : REFUSE a:0 b:0 text:code];
    });
}

- (void)onMain:(void (^)(CrystallSender *sender))block {
    dispatch_async(dispatch_get_main_queue(), ^{ block(self); });
}

- (void)tell:(uint32_t)op a:(uint32_t)a b:(uint32_t)b text:(NSString *)text {
    Command command = {.magic = {'C', 'R', 'S', 'C', 'M', '0', '0', '1'}, .sequence = ++_sequence, .op = op, .a = a, .b = b};
    if (text) strlcpy(command.text, text.UTF8String, sizeof(command.text));
    [_commands addObject:[NSData dataWithBytes:&command length:sizeof(command)]];
    [self sendCommand];
}

// One at a time: the helper takes the file away
- (void)sendCommand {
    if (!_commands.count || [NSFileManager.defaultManager fileExistsAtPath:_commandFile.path]) return;
    if ([_commands.firstObject writeToURL:_commandFile options:NSDataWritingAtomic error:nil]) [_commands removeObjectAtIndex:0];
}

- (void)look {
    [self sendCommand];
    if (_host && _engine.look) {
        int at[6] = {0};
        _engine.look(at);
        // A game that never said anything about its pointer: it shows one
        BOOL shown = at[2] || !at[3];
        HostSetPointer(_host, shown, at[4] > 0 ? (float) at[0] / at[4] : 0.5f, at[5] > 0 ? (float) at[1] / at[5] : 0.5f);
    }
    NSData *data = [NSData dataWithContentsOfURL:_feedFile];
    if (data.length != sizeof(Feed)) {
        // The game has ended, and the helper with it
        if (!data && _last && ![NSFileManager.defaultManager fileExistsAtPath:_feedFile.path]) {
            _last = nil;
            [_commands removeAllObjects];
            [self endStream];
            [self codeDone];
        }
        return;
    }
    if ([data isEqual:_last]) return;
    _last = data;
    Feed feed;
    [data getBytes:&feed length:sizeof(feed)];
    if (memcmp(feed.magic, "CRSTR001", 8) != 0) return;
    if (feed.state == CODE) {
        if (_asking) return;
        _asking = YES;
        [self onMain:^(CrystallSender *sender) { if (sender.codeWanted) sender.codeWanted(); }];
        return;
    }
    [self codeDone];
    if (feed.state == START) {
        [self endStream];
        [self begin:&feed];
    } else if (feed.state == STOPPED) {
        [self endStream];
    }
}

- (void)codeDone {
    if (!_asking) return;
    _asking = NO;
    [self onMain:^(CrystallSender *sender) { if (sender.codeOver) sender.codeOver(); }];
}

- (void)begin:(const Feed *)feed {
    _start = *feed;
    _session = feed->session;
    HostConfig config = {.keyLength = feed->keySize, .game = feed->game, .title = "Minecraft", .video = feed->video, .audio = feed->audio && _engine.tap, .input = feed->input};
    if (feed->game == 1928870) config.title = "Minecraft Legends";
    if (feed->game == 1672970) config.title = "Minecraft Dungeons";
    if (feed->game == 1912410) config.title = "Minecraft Dungeons II";
    memcpy(config.key, feed->key, 32);
    static const HostCallbacks callbacks = {Started, Keyframe, Key, Place, Move, Mouse, Pad, Ended};
    _host = HostCreate(&config, &callbacks, (__bridge void *) self);
    if (_host) [self tell:PORT a:_session b:HostPort(_host) text:nil];
    else [self tell:SHUT a:_session b:0 text:nil];
}

// On the queue; safe without a stream
- (void)endStream {
    if (!_host) return;
    Host *host = _host;
    if (_engine.tap) _engine.tap(NULL);
    SetVideo(nil);
    [_audio finish];
    BOOL came = _video != nil;
    _video = nil;
    _audio = nil;
    _host = NULL;
    HostDestroy(host);
    [self letGo];
    if (came) taken = false;
    if (came) [self tell:LEFT a:_session b:0 text:nil];
    [self tell:SHUT a:_session b:0 text:nil];
    if (came) [self onMain:^(CrystallSender *sender) { if (sender.streaming) sender.streaming(NO); }];
}

// What the PC's player still held
- (void)letGo {
    for (int i = 0; i < 256; i++) {
        if (_keys[i] && _engine.key) _engine.key(i, 0);
        _keys[i] = NO;
    }
    for (int i = 0; i < 5; i++) {
        static const unsigned up[5][2] = {{4, 0}, {0x10, 0}, {0x40, 0}, {0x100, 1}, {0x100, 2}};
        if (_buttons & 1u << i && _engine.pointer) _engine.pointer(0, 0, up[i][0], up[i][1]);
    }
    _buttons = 0;
    if (_engine.pad) for (int i = 0; i < 4; i++) _engine.pad(i, NULL);
}

#pragma mark What the PC says, on the host's thread

static void Started(void *context, const HostWish *asked) {
    CrystallSender *self = (__bridge CrystallSender *) context;
    HostWish wish = *asked;
    dispatch_async(self->_queue, ^{
        if (!self->_host || self->_video) return;
        self->_video = [[SenderVideo alloc] initWithOut:(SenderOut) {self->_host, HostSize, HostVideo, NULL} wish:wish
            width:(int) MIN(self->_start.width, 16384u) height:(int) MIN(self->_start.height, 16384u) most:20000 anew:10];
        bool free = false;
        if (self->_video && !atomic_compare_exchange_strong(&taken, &free, true)) self->_video = nil;
        if (!self->_video) {
            [self endStream];
            return;
        }
        [self tell:CAME a:self->_session b:0 text:nil];
        WatchPictures();
        SetVideo(self->_video);
        if (wish.audio && self->_engine.tap) {
            self->_audio = [[SenderAudio alloc] initWithHost:self->_host];
            self->_engine.tap(Tap);
        }
        [self onMain:^(CrystallSender *sender) { if (sender.streaming) sender.streaming(YES); }];
    });
}

static void Keyframe(void *context) {
    os_unfair_lock_lock(&videoLock);
    SenderVideo *now = video;
    os_unfair_lock_unlock(&videoLock);
    [now keyframe];
}

static void Ended(void *context) {
    CrystallSender *self = (__bridge CrystallSender *) context;
    Host *host = self->_host;
    dispatch_async(self->_queue, ^{ if (self->_host == host) [self endStream]; });
}

static SenderEngine *Engine(void *context) { return &((__bridge CrystallSender *) context)->_engine; }

static void Key(void *context, int key, bool down) {
    if (key < 0 || key > 255) return;
    ((__bridge CrystallSender *) context)->_keys[key] = down;
    if (Engine(context)->key) Engine(context)->key(key, down);
}

static void Place(void *context, float x, float y) {
    SenderEngine *engine = Engine(context);
    int at[6] = {0};
    if (engine->look) engine->look(at);
    if (engine->pointer && at[4] > 0 && at[5] > 0) engine->pointer((int) (x * (at[4] - 1) + 0.5f), (int) (y * (at[5] - 1) + 0.5f), 0x8001, 0);
}

static void Move(void *context, int dx, int dy) { if (Engine(context)->pointer) Engine(context)->pointer(dx, dy, 1, 0); }

static void Mouse(void *context, unsigned flags, int data) {
    unsigned *held = &((__bridge CrystallSender *) context)->_buttons;
    for (unsigned i = 0; i < 3; i++) {
        if (flags & 2u << i * 2) *held |= 1u << i;
        if (flags & 4u << i * 2) *held &= ~(1u << i);
    }
    unsigned extra = data == 2 ? 16 : 8;
    if (flags & 0x80) *held |= extra;
    if (flags & 0x100) *held &= ~extra;
    if (Engine(context)->pointer) Engine(context)->pointer(0, 0, flags, (unsigned) data);
}

static void Pad(void *context, int index, const HostPad *pad) {
    SenderEngine *engine = Engine(context);
    if (!engine->pad) return;
    SenderPad out = {.connected = 1};
    if (pad) {
        out.buttons = pad->buttons;
        out.leftTrigger = pad->lt;
        out.rightTrigger = pad->rt;
        out.lx = pad->lx;
        out.ly = pad->ly;
        out.rx = pad->rx;
        out.ry = pad->ry;
    }
    engine->pad(index, pad ? &out : NULL);
}

@end

#pragma mark - Without Steam

// The engine's sound as it is: 16 bits, 48 kHz. In a home network there is room for it, and it needs no decoder
@interface SenderSound : NSObject
@end

@implementation SenderSound {
    SenderOut _out;
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    uint64_t _at;
    double _between; // between two samples, if the engine has another rate
}

- (instancetype)initWithOut:(SenderOut)out {
    self = [super init];
    _out = out;
    _at = ringEnd;
    _queue = dispatch_queue_create("crystall.direct.sound", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_timer, DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    __weak SenderSound *weak = self;
    dispatch_source_set_event_handler(_timer, ^{ [weak send]; });
    dispatch_resume(_timer);
    return self;
}

- (void)send {
    uint32_t rate = ringRate;
    if (!rate) return;
    uint64_t end = atomic_load_explicit(&ringEnd, memory_order_acquire);
    if (end - _at > rate / 10) _at = end - rate / 50;
    double step = rate / 48000.0;
    int16_t out[480][2];
    while (end - _at > (uint64_t) (480 * step) + 2) {
        for (int i = 0; i < 480; i++) {
            const float *a = ring[_at % RING], *b = ring[(_at + 1) % RING];
            for (int c = 0; c < 2; c++) {
                float v = a[c] + (b[c] - a[c]) * (float) _between;
                out[i][c] = (int16_t) lrintf(MAX(-1, MIN(1, v)) * 32767);
            }
            _between += step;
            _at += (uint64_t) _between;
            _between -= (uint64_t) _between;
        }
        _out.audio(_out.context, (const uint8_t *) out, sizeof(out));
    }
}

- (void)finish {
    dispatch_source_cancel(_timer);
    dispatch_sync(_queue, ^{});
}

@end

@interface CrystallDirect : NSObject {
    @public CrystallSender *_player;
    SenderVideo *_picture;
    SenderSound *_sound;
}
@end
@implementation CrystallDirect
@end

__attribute__((visibility("default"))) void *CrystallDirectStart(const SenderEngine *engine, const SenderWish *wish, const SenderOut *out) {
    bool free = false;
    if (!atomic_compare_exchange_strong(&taken, &free, true)) return NULL;
    CrystallDirect *direct = [CrystallDirect new];
    direct->_player = [[CrystallSender alloc] initWithDrive:[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] engine:*engine];
    HostWish asked = {.width = wish->width, .height = wish->height, .framerate = wish->framerate, .kilobits = wish->kilobits};
    // A new start now and then only when the PC keeps the last seconds for a clip: each one is several pictures big
    direct->_picture = [[SenderVideo alloc] initWithOut:*out wish:asked width:0 height:0 most:40000 anew:wish->anew >= 2 ? wish->anew : 2];
    if (!direct->_picture) {
        taken = false;
        return NULL;
    }
    WatchPictures();
    SetVideo(direct->_picture);
    if (wish->audio && engine->tap) {
        direct->_sound = [[SenderSound alloc] initWithOut:*out];
        ringAloud = wish->both;
        engine->tap(Tap);
    }
    return (void *) CFBridgingRetain(direct);
}

static uint32_t Big(const uint8_t *p) { return (uint32_t) p[0] << 24 | (uint32_t) p[1] << 16 | (uint32_t) p[2] << 8 | p[3]; }
static float BigFloat(const uint8_t *p) {
    uint32_t bits = Big(p);
    float value;
    memcpy(&value, &bits, 4);
    return value;
}

__attribute__((visibility("default"))) void CrystallDirectInput(void *stream, const uint8_t *data, size_t length) {
    CrystallDirect *direct = (__bridge CrystallDirect *) stream;
    void *player = (__bridge void *) direct->_player;
    if (!length) return;
    const uint8_t *p = data + 1;
    switch (data[0]) {
        case 1: if (length == 3) Key(player, p[0], p[1]); break;
        case 2:
            if (length == 9) {
                float x = BigFloat(p), y = BigFloat(p + 4);
                if (x >= 0 && x <= 1 && y >= 0 && y <= 1) Place(player, x, y);
            }
            break;
        case 3: if (length == 9) Move(player, (int) Big(p), (int) Big(p + 4)); break;
        case 4: if (length == 9) Mouse(player, Big(p) & 0x9FE, (int) Big(p + 4)); break;
        case 5: {
            if (length != 2 && length != 14) break;
            if (p[0] > 3) break;
            if (length == 2) { Pad(player, p[0], NULL); break; }
            // XINPUT_GAMEPAD, little-endian as everything here
            HostPad pad;
            memcpy(&pad.buttons, p + 1, 2);
            pad.lt = p[3];
            pad.rt = p[4];
            memcpy(&pad.lx, p + 5, 8);
            Pad(player, p[0], &pad);
            break;
        }
        case 6: Keyframe(NULL); break;
        case 11: [direct->_player letGo]; break; // one of several has left
        case 9: if (length == 5) [direct->_picture kilobits:(int) MIN(MAX(Big(p), 500), 40000)]; break;
        case 8:
            if (length < 64 && direct->_player->_engine.text) {
                char text[64] = {0};
                memcpy(text, p, length - 1);
                direct->_player->_engine.text(text);
            }
            break;
    }
}

__attribute__((visibility("default"))) void CrystallDirectStop(void *stream) {
    CrystallDirect *direct = CFBridgingRelease(stream);
    if (direct->_player->_engine.tap) direct->_player->_engine.tap(NULL);
    ringAloud = false;
    SetVideo(nil);
    [direct->_sound finish];
    [direct->_player letGo];
    taken = false;
}
