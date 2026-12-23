// Streams a game from the Steam on your PC into Crystall (Steam Remote Play), with IHSlib
// (github.com/mariotaku/ihslib, LGPL 3). The PC runs the game: no JIT and no game files on this device.
// Built as Crystall.app/Frameworks/libcrystallstream.dylib by scripts/steam_stream.sh and loaded by CrystallGames.m.
#import <AVFoundation/AVFoundation.h>
#import <GameController/GameController.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <libkern/OSByteOrder.h>
#import "../pclink/wire.h"
#import "pad.h"

// The game the PC starts with the stream: its Steam number (scripts/steam_stream.sh adds it to the library's request)
uint64_t CrystallStreamGame;
// The picture it sends (platform.c)
extern int CrystallStreamWidth, CrystallStreamHeight, CrystallStreamRate, CrystallStreamKbps;

// Chosen on Crystall's Steam page
static void ReadPictureSettings(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSInteger height = [defaults integerForKey:@"crystall.stream.height"], rate = [defaults integerForKey:@"crystall.stream.rate"],
              mbit = [defaults integerForKey:@"crystall.stream.mbit"];
    CrystallStreamHeight = height == 720 || height == 1440 ? (int)height : 1080;
    CrystallStreamWidth = CrystallStreamHeight * 16 / 9;
    CrystallStreamRate = rate == 30 || rate == 120 ? (int)rate : 60;
    CrystallStreamKbps = (mbit >= 5 && mbit <= 100 ? (int)mbit : 30) * 1000;
}

static NSString *(^translate)(NSString *key);
static NSString *T(NSString *key) {
    key = [@"crystall.stream." stringByAppendingString:key];
    return translate ? translate(key) : key;
}

static void OnMain(dispatch_block_t block) { dispatch_async(dispatch_get_main_queue(), block); }
static void InBackground(dispatch_block_t block) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), block); }

#pragma mark - What Crystall remembers: its own identity and the PCs it is paired with

@interface CSStore : NSObject
@property(nonatomic) NSMutableDictionary *values;
@end

@implementation CSStore

+ (NSURL *)file {
    NSURL *folder = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask
                                                appropriateForURL:nil create:YES error:nil];
    return [folder URLByAppendingPathComponent:@"steam-stream.plist"];
}

- (instancetype)init {
    self = [super init];
    NSData *data = [NSData dataWithContentsOfURL:CSStore.file];
    id saved = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:nil error:nil] : nil;
    self.values = [saved isKindOfClass:NSMutableDictionary.class] ? saved : [NSMutableDictionary new];
    if ([self.values[@"key"] length] != 32 || ![self.values[@"device"] isKindOfClass:NSString.class]) {
        uint8_t key[32];
        uint64_t device;
        arc4random_buf(key, sizeof(key));
        arc4random_buf(&device, sizeof(device));
        self.values = [@{@"key": [NSData dataWithBytes:key length:32],
                         @"device": [NSString stringWithFormat:@"%llu", device >> 1 | 1],
                         @"pcs": [NSMutableDictionary new]} mutableCopy];
        [self save];
    }
    return self;
}

- (void)save {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:self.values format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    NSURL *file = CSStore.file;
    // The key lets this device stream from the PC: not into backups
    [data writeToURL:file options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
    [file setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
}

- (NSMutableDictionary *)pcs {
    if (![self.values[@"pcs"] isKindOfClass:NSMutableDictionary.class]) self.values[@"pcs"] = [NSMutableDictionary new];
    return self.values[@"pcs"];
}

@end

#pragma mark - Picture

@interface CSVideoView : UIView {
    NSData *sps, *pps;
    CMVideoFormatDescriptionRef format;
}
@property(nonatomic) AVSampleBufferDisplayLayer *display;
@end

@implementation CSVideoView

+ (Class)layerClass { return AVSampleBufferDisplayLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.display = (AVSampleBufferDisplayLayer *)self.layer;
    self.display.videoGravity = AVLayerVideoGravityResizeAspect;
    self.backgroundColor = UIColor.blackColor;
    self.userInteractionEnabled = NO;
    return self;
}

- (void)dealloc {
    if (format) CFRelease(format);
}

// What the last picture measures
- (CGSize)size {
    if (!format) return CGSizeZero;
    CMVideoDimensions size = CMVideoFormatDescriptionGetDimensions(format);
    return CGSizeMake(size.width, size.height);
}

// One picture in H.264 with start codes (00 00 01), as the PC sends it. Network thread.
- (IHS_StreamVideoSubmitResult)submit:(const uint8_t *)data length:(size_t)length {
    NSMutableData *units = [NSMutableData dataWithCapacity:length + 64];
    BOOL changed = NO;
    size_t at = 0;
    while (at + 3 <= length && !(data[at] == 0 && data[at + 1] == 0 && data[at + 2] == 1)) at++;
    while (at + 3 < length) {
        size_t start = at + 3, end = start;
        while (end + 3 <= length && !(data[end] == 0 && data[end + 1] == 0 && data[end + 2] == 1)) end++;
        if (end + 3 > length) end = at = length;
        else at = end;
        while (end > start && data[end - 1] == 0) end--;
        if (end == start) continue;
        int type = data[start] & 0x1f;
        if (type == 7 || type == 8) {
            NSData *set = [NSData dataWithBytes:data + start length:end - start];
            if (![set isEqual:type == 7 ? sps : pps]) {
                if (type == 7) sps = set;
                else pps = set;
                changed = YES;
            }
        } else if (type != 9) {
            uint32_t size = htonl((uint32_t)(end - start));
            [units appendBytes:&size length:4];
            [units appendBytes:data + start length:end - start];
        }
    }
    if (changed && sps && pps) {
        const uint8_t *sets[] = {sps.bytes, pps.bytes};
        const size_t sizes[] = {sps.length, pps.length};
        CMVideoFormatDescriptionRef made = NULL;
        if (CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, sets, sizes, 4, &made) == noErr) {
            if (format) CFRelease(format);
            format = made;
        }
    }
    if (!format) return IHS_StreamVideoSubmitReportLost;
    if (!units.length) return IHS_StreamVideoSubmitOK;
    if (self.display.status == AVQueuedSampleBufferRenderingStatusFailed) {
        [self.display flush];
        return IHS_StreamVideoSubmitReportLost; // asks for a whole picture
    }

    CMBlockBufferRef block = NULL;
    CMSampleBufferRef sample = NULL;
    size_t size = units.length;
    if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, size, NULL, NULL, 0, size, kCMBlockBufferAssureMemoryNowFlag, &block) != noErr) {
        return IHS_StreamVideoSubmitReportLost;
    }
    CMBlockBufferReplaceDataBytes(units.bytes, block, 0, size);
    if (CMSampleBufferCreateReady(NULL, block, format, 1, 0, NULL, 1, &size, &sample) == noErr) {
        CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, true);
        CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments, 0),
                             kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
        [self.display enqueueSampleBuffer:sample];
        CFRelease(sample);
    }
    CFRelease(block);
    return IHS_StreamVideoSubmitOK;
}

@end

#pragma mark - Sound

@interface CSSound : NSObject {
    AVAudioEngine *engine;
    AVAudioPlayerNode *player;
    AVAudioFormat *output;
    AVAudioConverter *converter;
    uint32_t channels, packetFrames;
    id observer, interruption;
}
@property(atomic) NSInteger waiting; // frames
@property(nonatomic) BOOL quiet; // while Crystall's startup covers the stream
@end

@implementation CSSound

- (void)start:(const IHS_StreamAudioConfig *)config {
    @synchronized(self) {
        [self stop];
        channels = MAX(1, MIN(2, config->channels));
        packetFrames = 0;
        self.waiting = 0;
        output = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:channels];
        engine = [AVAudioEngine new];
        player = [AVAudioPlayerNode new];
        [engine attachNode:player];
        [engine connect:player to:engine.mainMixerNode format:output];
        engine.mainMixerNode.outputVolume = self.quiet ? 0 : 1;
        [self play];
        // Headphones in or out: the engine stops by itself
        __weak CSSound *weakSelf = self;
        observer = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification object:engine
                                                                    queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [weakSelf play];
        }];
        // After a call or an alarm
        interruption = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionInterruptionNotification object:nil
                                                                        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if ([note.userInfo[AVAudioSessionInterruptionTypeKey] integerValue] != AVAudioSessionInterruptionTypeEnded) return;
            [AVAudioSession.sharedInstance setActive:YES error:nil];
            [weakSelf play];
        }];
    }
}

- (void)play {
    @synchronized(self) {
        NSError *error;
        if (!engine) return;
        if (!engine.running && ![engine startAndReturnError:&error]) {
            NSLog(@"[Stream] No sound: %@", error);
            return;
        }
        [player play];
    }
}

- (void)stop {
    @synchronized(self) {
        if (observer) [NSNotificationCenter.defaultCenter removeObserver:observer];
        if (interruption) [NSNotificationCenter.defaultCenter removeObserver:interruption];
        observer = interruption = nil;
        [player stop];
        [engine stop];
        engine = nil;
        player = nil;
        converter = nil;
    }
}

// Comes in softly
- (void)fadeIn {
    self.quiet = NO;
    __weak CSSound *weakSelf = self;
    for (int step = 1; step <= 20; step++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, step * NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{
            CSSound *sound = weakSelf;
            if (!sound || sound.quiet) return;
            @synchronized(sound) { sound->engine.mainMixerNode.outputVolume = step / 20.0f; }
        });
    }
}

- (void)schedule:(AVAudioPCMBuffer *)buffer {
    NSInteger frames = buffer.frameLength;
    @synchronized(self) { self.waiting += frames; }
    __weak CSSound *weakSelf = self;
    [player scheduleBuffer:buffer completionHandler:^{
        CSSound *sound = weakSelf;
        if (!sound) return;
        // Not on the player's own thread: stop waits for it with the lock held
        InBackground(^{ @synchronized(sound) { sound.waiting = MAX(0, sound.waiting - frames); } });
    }];
}

// From another iPhone or iPad: 16-bit stereo at 48 kHz
- (void)submitPlain:(const uint8_t *)data length:(size_t)length {
    @synchronized(self) {
        uint32_t frames = (uint32_t)(length / 4);
        if (!engine.running || channels != 2 || !frames || frames > 48000) return;
        if (self.waiting > 48000 * 12 / 100) return;
        // A little silence first, so that the next pieces arrive in time
        uint32_t before = self.waiting == 0 ? 1440 : 0;
        AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:output frameCapacity:before + frames];
        pcm.frameLength = before + frames;
        for (uint32_t c = 0; c < 2; c++) {
            float *to = pcm.floatChannelData[c];
            memset(to, 0, before * sizeof(float));
            for (uint32_t i = 0; i < frames; i++) {
                int16_t value;
                memcpy(&value, data + i * 4 + c * 2, 2);
                to[before + i] = value / 32768.0f;
            }
        }
        [self schedule:pcm];
    }
}

// One Opus packet
- (void)submit:(const uint8_t *)data length:(size_t)length {
    @synchronized(self) {
        if (!engine.running || length < 1) return;
        int kind = data[0] >> 3, count = data[0] & 3;
        static const uint32_t silk[] = {480, 960, 1920, 2880}, celt[] = {120, 240, 480, 960};
        uint32_t frames = kind < 12 ? silk[kind & 3] : kind < 16 ? (kind & 1 ? 960 : 480) : celt[kind & 3];
        frames *= count == 0 ? 1 : count < 3 ? 2 : length > 1 ? data[1] & 0x3f : 1;
        if (!frames || frames > 5760) return;
        if (!converter || frames != packetFrames) {
            packetFrames = frames;
            AudioStreamBasicDescription opus = {.mSampleRate = 48000, .mFormatID = kAudioFormatOpus,
                                                .mFramesPerPacket = frames, .mChannelsPerFrame = channels};
            AVAudioFormat *input = [[AVAudioFormat alloc] initWithStreamDescription:&opus];
            converter = input ? [[AVAudioConverter alloc] initFromFormat:input toFormat:output] : nil;
        }
        if (!converter) return;
        AVAudioCompressedBuffer *packet = [[AVAudioCompressedBuffer alloc] initWithFormat:converter.inputFormat packetCapacity:1 maximumPacketSize:length];
        memcpy(packet.data, data, length);
        packet.byteLength = (AVAudioFrameCount)length;
        packet.packetCount = 1;
        packet.packetDescriptions[0] = (AudioStreamPacketDescription){.mStartOffset = 0, .mVariableFramesInPacket = 0, .mDataByteSize = (UInt32)length};
        AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:output frameCapacity:frames];
        __block BOOL given = NO;
        AVAudioConverterOutputStatus status = [converter convertToBuffer:pcm error:nil
            withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount wanted, AVAudioConverterInputStatus *inputStatus) {
                *inputStatus = given ? AVAudioConverterInputStatus_NoDataNow : AVAudioConverterInputStatus_HaveData;
                if (given) return nil;
                given = YES;
                return packet;
            }];
        if (status == AVAudioConverterOutputStatus_Error || !pcm.frameLength) return;
        if (self.waiting > 48000 * 12 / 100) return; // too far behind the picture: left out
        if (self.waiting == 0) {
            // A little silence first, so that the next packets arrive in time
            AVAudioPCMBuffer *silence = [[AVAudioPCMBuffer alloc] initWithPCMFormat:output frameCapacity:1440];
            silence.frameLength = 1440;
            for (uint32_t c = 0; c < channels; c++) memset(silence.floatChannelData[c], 0, 1440 * sizeof(float));
            [self schedule:silence];
        }
        [self schedule:pcm];
    }
}

@end

#pragma mark - Touch controls

enum { CSLeftTrigger = 100, CSRightTrigger, CSLeftStick, CSRightStick };

@interface CSButton : UIView
@property(nonatomic) NSInteger what;
@property(nonatomic) BOOL pressed;
@end

@implementation CSButton

- (instancetype)initWithWhat:(NSInteger)what text:(NSString *)text color:(UIColor *)color {
    self = [super initWithFrame:CGRectZero];
    self.what = what;
    self.userInteractionEnabled = NO;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.layer.borderWidth = 1.5;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.45].CGColor;
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:label];
    return self;
}

- (void)place:(CGPoint)center radius:(CGFloat)radius {
    self.bounds = CGRectMake(0, 0, radius * 2, radius * 2);
    self.center = center;
    self.layer.cornerRadius = radius;
    UILabel *label = self.subviews.firstObject;
    label.frame = CGRectInset(self.bounds, radius * 0.3, radius * 0.3);
    label.font = [UIFont systemFontOfSize:radius * 0.8 weight:UIFontWeightBold];
}

- (void)setPressed:(BOOL)pressed {
    _pressed = pressed;
    self.backgroundColor = pressed ? [UIColor colorWithWhite:1 alpha:0.45] : [UIColor colorWithWhite:0 alpha:0.35];
}

@end

@interface CSPadView : UIView {
    NSArray<CSButton *> *buttons;
    CSButton *leftBase, *rightBase, *leftKnob, *rightKnob;
    CGPoint leftRest, rightRest;
    CGFloat unit;
    NSMapTable<UITouch *, NSNumber *> *touches;
    // Moving the buttons: the fingers with what they drag. Own places are kept as a part of the free area,
    // apart for a wide and a tall screen
    NSMapTable<UITouch *, CSButton *> *drags;
    NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *places;
    CGFloat size, strength;
    UIView *panel;
    UISlider *sizeSlider, *strengthSlider;
}
@property(nonatomic) PadState state;
@property(nonatomic) BOOL editing;
@end

@implementation CSPadView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.multipleTouchEnabled = YES;
    touches = [NSMapTable weakToStrongObjectsMapTable];
    drags = [NSMapTable weakToStrongObjectsMapTable];
    [self readPlaces];
    UIColor *white = [UIColor colorWithWhite:1 alpha:0.85];
    CSButton *(^make)(NSInteger, NSString *, UIColor *) = ^(NSInteger what, NSString *text, UIColor *color) {
        CSButton *button = [[CSButton alloc] initWithWhat:what text:text color:color];
        [self addSubview:button];
        return button;
    };
    leftBase = make(CSLeftStick, @"", white);
    rightBase = make(CSRightStick, @"", white);
    leftKnob = make(CSLeftStick, @"", white);
    rightKnob = make(CSRightStick, @"", white);
    leftKnob.backgroundColor = rightKnob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
    buttons = @[
        make(PAD_A, @"A", UIColor.systemGreenColor), make(PAD_B, @"B", UIColor.systemRedColor),
        make(PAD_X, @"X", UIColor.systemBlueColor), make(PAD_Y, @"Y", UIColor.systemYellowColor),
        make(PAD_UP, @"▲", white), make(PAD_DOWN, @"▼", white), make(PAD_LEFT, @"◀", white), make(PAD_RIGHT, @"▶", white),
        make(CSLeftTrigger, @"LT", white), make(PAD_LB, @"LB", white), make(PAD_LS, @"L3", white),
        make(CSRightTrigger, @"RT", white), make(PAD_RB, @"RB", white), make(PAD_RS, @"R3", white),
        make(PAD_BACK, @"⧉", white), make(PAD_START, @"☰", white),
    ];
    return self;
}

- (void)readPlaces {
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.stream.buttons"];
    places = [NSMutableDictionary new];
    if ([saved[@"places"] isKindOfClass:NSDictionary.class]) [places addEntriesFromDictionary:saved[@"places"]];
    NSNumber *savedSize = saved[@"size"], *savedStrength = saved[@"strength"];
    size = [savedSize isKindOfClass:NSNumber.class] ? MAX(0.6, MIN(1.6, savedSize.doubleValue)) : 1;
    strength = [savedStrength isKindOfClass:NSNumber.class] ? MAX(0.2, MIN(1, savedStrength.doubleValue)) : 1;
}

- (void)savePlaces {
    [NSUserDefaults.standardUserDefaults setObject:@{@"places": places, @"size": @(size), @"strength": @(strength)}
                                            forKey:@"crystall.stream.buttons"];
}

- (CGRect)area { return UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets); }

- (NSString *)placeKey:(NSInteger)what {
    return [NSString stringWithFormat:@"%@%ld", self.bounds.size.width > self.bounds.size.height ? @"wide" : @"tall", (long)what];
}

// Where the player put it, or its usual place
- (CGPoint)placeOf:(NSInteger)what usual:(CGPoint)usual radius:(CGFloat)radius {
    CGRect area = self.area;
    NSArray<NSNumber *> *own = places[[self placeKey:what]];
    if (![own isKindOfClass:NSArray.class] || own.count != 2) return usual;
    CGFloat x = area.origin.x + own[0].doubleValue * area.size.width, y = area.origin.y + own[1].doubleValue * area.size.height;
    return CGPointMake(MAX(CGRectGetMinX(area) + radius, MIN(CGRectGetMaxX(area) - radius, x)),
                       MAX(CGRectGetMinY(area) + radius, MIN(CGRectGetMaxY(area) - radius, y)));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect area = self.area;
    if (area.size.width < 1 || area.size.height < 1) return;
    CGFloat r = unit = MAX(20, MIN(34, MIN(area.size.width, area.size.height) * 0.055)) * size;
    CGFloat left = CGRectGetMinX(area) + r * 0.6, right = CGRectGetMaxX(area) - r * 0.6;
    CGFloat top = CGRectGetMinY(area) + r * 0.6, bottom = CGRectGetMaxY(area) - r * 0.6, middle = CGRectGetMidX(area);
    leftRest = CGPointMake(left + r * 3.4, bottom - r * 3.6);
    rightRest = CGPointMake(right - r * 10.2, bottom - r * 2.4);
    CGPoint face = CGPointMake(right - r * 3.4, bottom - r * 3.6), cross = CGPointMake(left + r * 10.2, bottom - r * 2.4);
    CGFloat f = r * 2.1, d = r * 1.5;
    CGPoint all[] = {
        {face.x, face.y + f}, {face.x + f, face.y}, {face.x - f, face.y}, {face.x, face.y - f},
        {cross.x, cross.y - d}, {cross.x, cross.y + d}, {cross.x - d, cross.y}, {cross.x + d, cross.y},
        {left + r, top + r}, {left + r * 3.6, top + r}, {left + r * 6.2, top + r},
        {right - r, top + r}, {right - r * 3.6, top + r}, {right - r * 6.2, top + r},
        {middle - r * 1.4, bottom - r * 0.8}, {middle + r * 1.4, bottom - r * 0.8},
    };
    const CGPoint *usual = all; // a block cannot hold an array
    [buttons enumerateObjectsUsingBlock:^(CSButton *button, NSUInteger i, BOOL *stop) {
        CGFloat radius = i >= 4 && i < 8 ? r * 0.85 : i >= 14 ? r * 0.8 : r * 1.1;
        [button place:[self placeOf:button.what usual:usual[i] radius:radius] radius:radius];
        button.alpha = self->strength;
    }];
    leftRest = [self placeOf:CSLeftStick usual:leftRest radius:r * 2.3];
    rightRest = [self placeOf:CSRightStick usual:rightRest radius:r * 2.3];
    leftBase.alpha = rightBase.alpha = leftKnob.alpha = rightKnob.alpha = strength;
    [leftBase place:leftRest radius:r * 2.3];
    [rightBase place:rightRest radius:r * 2.3];
    [leftKnob place:leftRest radius:r];
    [rightKnob place:rightRest radius:r];
}

#pragma mark Moving the buttons

- (void)setEditing:(BOOL)editing {
    if (_editing == editing) return;
    [self letGo];
    _editing = editing;
    [drags removeAllObjects];
    if (!editing) {
        [panel removeFromSuperview];
        panel = nil;
        [self savePlaces];
        return;
    }
    UILabel *(^label)(NSString *, UIFontTextStyle) = ^(NSString *text, UIFontTextStyle style) {
        UILabel *made = [UILabel new];
        made.text = text;
        made.font = [UIFont preferredFontForTextStyle:style];
        made.numberOfLines = 0;
        return made;
    };
    __weak CSPadView *weakSelf = self;
    UISlider *(^slider)(CGFloat, CGFloat, CGFloat, NSString *) = ^(CGFloat from, CGFloat to, CGFloat value, NSString *name) {
        UISlider *made = [UISlider new];
        made.minimumValue = from;
        made.maximumValue = to;
        made.value = value;
        made.accessibilityLabel = name;
        [made addAction:[UIAction actionWithHandler:^(UIAction *a) { [weakSelf slid]; }] forControlEvents:UIControlEventValueChanged];
        return made;
    };
    sizeSlider = slider(0.6, 1.6, size, T(@"buttons.size"));
    strengthSlider = slider(0.2, 1, strength, T(@"buttons.strength"));
    UIButtonConfiguration *plain = [UIButtonConfiguration grayButtonConfiguration], *filled = [UIButtonConfiguration filledButtonConfiguration];
    plain.title = T(@"buttons.reset");
    filled.title = T(@"buttons.done");
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
        [UIButton buttonWithConfiguration:plain primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [weakSelf resetPlaces]; }]],
        [UIButton buttonWithConfiguration:filled primaryAction:[UIAction actionWithHandler:^(UIAction *a) { weakSelf.editing = NO; }]]]];
    row.spacing = 10;
    row.distribution = UIStackViewDistributionFillEqually;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        label(T(@"buttons.note"), UIFontTextStyleSubheadline), label(T(@"buttons.size"), UIFontTextStyleFootnote), sizeSlider,
        label(T(@"buttons.strength"), UIFontTextStyleFootnote), strengthSlider, row]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 6;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    card.layer.cornerRadius = 18;
    card.clipsToBounds = YES;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card.contentView addSubview:stack];
    [self addSubview:card];
    panel = card;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:14],
        [stack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-14],
        [stack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-16],
        [card.centerXAnchor constraintEqualToAnchor:self.centerXAnchor], [card.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:290],
    ]];
}

- (void)slid {
    size = sizeSlider.value;
    strength = strengthSlider.value;
    [self setNeedsLayout];
}

- (void)resetPlaces {
    [places removeAllObjects];
    sizeSlider.value = strengthSlider.value = 1;
    [self slid];
}

// The button or stick to drag from here
- (CSButton *)dragAt:(CGPoint)point {
    CSButton *button = [self buttonAt:point];
    if (button) return button;
    for (CSButton *base in @[leftBase, rightBase]) {
        if (hypot(point.x - base.center.x, point.y - base.center.y) < base.bounds.size.width / 2) return base;
    }
    return nil;
}

- (void)drag:(CSButton *)button by:(UITouch *)touch {
    CGPoint now = [touch locationInView:self], before = [touch previousLocationInView:self];
    CGRect area = self.area;
    if (area.size.width < 1 || area.size.height < 1) return;
    CGFloat x = (button.center.x + now.x - before.x - area.origin.x) / area.size.width;
    CGFloat y = (button.center.y + now.y - before.y - area.origin.y) / area.size.height;
    places[[self placeKey:button.what]] = @[@(MAX(0, MIN(1, x))), @(MAX(0, MIN(1, y)))];
    [self setNeedsLayout];
    [self layoutIfNeeded]; // the next finger adds to where it is now
}

- (void)letGo {
    for (UITouch *touch in touches.keyEnumerator.allObjects) [self touchesEnded:[NSSet setWithObject:touch] withEvent:nil];
    self.state = (PadState){0};
}

- (CSButton *)buttonAt:(CGPoint)point {
    CSButton *best = nil;
    CGFloat nearest = CGFLOAT_MAX;
    for (CSButton *button in buttons) {
        CGFloat distance = hypot(point.x - button.center.x, point.y - button.center.y);
        if (distance < button.bounds.size.width / 2 + unit * 0.35 && distance < nearest) {
            nearest = distance;
            best = button;
        }
    }
    return best;
}

- (void)press:(NSInteger)what down:(BOOL)down {
    PadState state = self.state;
    if (what == CSLeftTrigger) state.lt = down;
    else if (what == CSRightTrigger) state.rt = down;
    else if (down) state.buttons |= 1u << what;
    else state.buttons &= ~(1u << what);
    self.state = state;
    for (CSButton *button in buttons) {
        if (button.what == what) button.pressed = down;
    }
}

- (void)stick:(NSInteger)what to:(CGPoint)point {
    BOOL isLeft = what == CSLeftStick;
    CSButton *base = isLeft ? leftBase : rightBase, *knob = isLeft ? leftKnob : rightKnob;
    CGFloat reach = unit * 2, x = (point.x - base.center.x) / reach, y = (point.y - base.center.y) / reach, length = hypot(x, y);
    if (length > 1) {
        x /= length;
        y /= length;
    }
    knob.center = CGPointMake(base.center.x + x * reach, base.center.y + y * reach);
    PadState state = self.state;
    if (isLeft) {
        state.lx = x;
        state.ly = -y;
    } else {
        state.rx = x;
        state.ry = -y;
    }
    self.state = state;
}

- (void)touchesBegan:(NSSet<UITouch *> *)began withEvent:(UIEvent *)event {
    for (UITouch *touch in began) {
        CGPoint point = [touch locationInView:self];
        if (self.editing) {
            CSButton *dragged = [self dragAt:point];
            if (dragged) [drags setObject:dragged forKey:touch];
            continue;
        }
        CSButton *button = [self buttonAt:point];
        if (button) {
            [touches setObject:@(button.what) forKey:touch];
            [self press:button.what down:YES];
            continue;
        }
        // The sticks come to the finger: the left one anywhere on the left, the right one anywhere on the right
        NSInteger stick = point.x < CGRectGetMidX(self.bounds) ? CSLeftStick : CSRightStick;
        BOOL used = NO;
        for (UITouch *other in touches.keyEnumerator) used |= [touches objectForKey:other].integerValue == stick;
        if (used) continue;
        [touches setObject:@(stick) forKey:touch];
        (stick == CSLeftStick ? leftBase : rightBase).center = point;
        [self stick:stick to:point];
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)moved withEvent:(UIEvent *)event {
    for (UITouch *touch in moved) {
        CSButton *dragged = [drags objectForKey:touch];
        if (dragged) {
            [self drag:dragged by:touch];
            continue;
        }
        NSInteger what = [touches objectForKey:touch].integerValue;
        if ([touches objectForKey:touch] && what >= CSLeftStick) [self stick:what to:[touch locationInView:self]];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)ended withEvent:(UIEvent *)event {
    for (UITouch *touch in ended) {
        [drags removeObjectForKey:touch];
        NSNumber *what = [touches objectForKey:touch];
        if (!what) continue;
        [touches removeObjectForKey:touch];
        if (what.integerValue < CSLeftStick) {
            [self press:what.integerValue down:NO];
        } else {
            BOOL isLeft = what.integerValue == CSLeftStick;
            (isLeft ? leftBase : rightBase).center = isLeft ? leftRest : rightRest;
            [self stick:what.integerValue to:isLeft ? leftRest : rightRest];
        }
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)cancelled withEvent:(UIEvent *)event {
    [self touchesEnded:cancelled withEvent:event];
}

- (void)setHidden:(BOOL)hidden {
    if (hidden && !self.hidden) {
        self.editing = NO;
        [self letGo];
    }
    [super setHidden:hidden];
}

@end

#pragma mark - The screen

// The keyboard on the screen: text goes to the PC as text, so it does not matter which language the PC's keyboard has
@interface CSTyping : UIView <UIKeyInput>
@property(nonatomic, copy) void (^text)(NSString *text);
@property(nonatomic, copy) void (^key)(NSInteger code);
@end

@implementation CSTyping {
    UIToolbar *bar;
}

- (BOOL)canBecomeFirstResponder { return YES; }
- (BOOL)hasText { return YES; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }
- (UITextAutocapitalizationType)autocapitalizationType { return UITextAutocapitalizationTypeNone; }
- (UITextSpellCheckingType)spellCheckingType { return UITextSpellCheckingTypeNo; }
- (UIKeyboardAppearance)keyboardAppearance { return UIKeyboardAppearanceDark; }

- (void)insertText:(NSString *)text {
    if (GCKeyboard.coalescedKeyboard) return; // its keys go to the PC already
    if ([text isEqualToString:@"\n"]) self.key(40);
    else if ([text isEqualToString:@"\t"]) self.key(43);
    else if ([text isEqualToString:@" "]) self.key(44);
    else self.text(text);
}

- (void)deleteBackward {
    if (!GCKeyboard.coalescedKeyboard) self.key(42);
}

- (UIView *)inputAccessoryView {
    if (bar) return bar;
    bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    __weak CSTyping *weakSelf = self;
    UIBarButtonItem *(^item)(NSString *, NSString *, NSInteger) = ^(NSString *title, NSString *image, NSInteger code) {
        return [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:title image:image ? [UIImage systemImageNamed:image] : nil
            identifier:nil handler:^(UIAction *a) { weakSelf.key(code); }]];
    };
    UIBarButtonItem *space = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:@""
        image:[UIImage systemImageNamed:@"keyboard.chevron.compact.down"] identifier:nil handler:^(UIAction *a) { [weakSelf resignFirstResponder]; }]];
    bar.items = @[item(@"Esc", nil, 41), item(@"Tab", nil, 43), space, item(@"", @"arrow.left", 80), item(@"", @"arrow.up", 82),
                  item(@"", @"arrow.down", 81), item(@"", @"arrow.right", 79), space, close];
    return bar;
}

@end

typedef NS_ENUM(NSInteger, CSTouch) { CSTouchAutomatic, CSTouchPad, CSTouchMouse, CSTouchOff };

@interface CrystallStreamController : UIViewController {
    IHS_Client *client;
    IHS_Session *session;
    IHS_HIDProvider *provider;
    IHS_HostInfo host;          // the chosen PC
    NSMutableArray<NSValue *> *hosts;
    NSMutableSet<NSString *> *known;
    uint64_t steamID;
    BOOL connected, leaving, busy, ending;
    NSTimer *searchTimer, *padTimer, *connectTimer;
    CADisplayLink *link;
    CGSize pictureSize;
    NSString *oldCategory;
    AVAudioSessionCategoryOptions oldOptions;
    // A finger as the mouse
    NSMutableSet<UITouch *> *fingers;
    BOOL fingerDown, twoFingers, twoMoved;
    IHS_StreamInputMouseButton fingerSide;
    NSInteger fingerWaits;
    CGPoint fingerAt, twoAt;
    // A real keyboard and mouse
    GCKeyboard *takenKeyboard;
    GCMouse *takenMouse;
    NSMutableSet<NSNumber *> *keys;
    CGPoint pointer; // 0 to 1
    double restX, restY;
    // Another iPhone or iPad instead of a PC
    BOOL wireOpen, wireDark;
    CFTimeInterval wireAsked, wireTick;
    PadState wirePad;
    NSMutableSet<NSNumber *> *wireHeld; // what the gamepad holds in Minecraft Java: keys as Windows names them, 1000 and up are mouse buttons
    uint32_t wireStale; // gamepad buttons that were down when a menu came or went: nothing until they are let go
    BOOL wireMenu;
    double wireWheel;
}
@property(nonatomic) id<CrystallWire> wire;
@property(nonatomic) NSString *wireName;
// Crystall's startup: it covers the stream while the PC connects, and with it Steam's own
@property(nonatomic) UIView *startup;
@property(nonatomic) WKWebView *startupPage;
@property(nonatomic) AVAudioPlayer *startupSound;
@property(nonatomic) NSInteger startupNumber;
@property(nonatomic) CFTimeInterval startupBegan;
@property(nonatomic) CSTyping *typing;
@property(nonatomic) UIImageView *arrow;
@property(nonatomic) BOOL cursorShown;
// A Steam number, "library" (everything, in Big Picture) or "desktop"
@property(nonatomic) NSString *game;
@property(nonatomic) CSStore *store;
@property(nonatomic) CSVideoView *video;
@property(nonatomic) CSSound *sound;
@property(nonatomic) CSPadView *pad;
@property(nonatomic) UIButton *menuButton;
@property(nonatomic) UIView *card;
@property(nonatomic) UILabel *heading, *message, *pin;
@property(nonatomic) UIActivityIndicatorView *spinner;
@property(nonatomic) UIStackView *list;
@property(nonatomic) UIButton *addressButton, *againButton;
@property(nonatomic) CSTouch touch;
- (void)found:(IHS_HostInfo)info;
- (void)cursor:(BOOL)shown at:(CGPoint)at;
- (void)tapKey:(NSInteger)code;
- (void)paired:(IHS_HostInfo)info steam:(uint64_t)steam key:(NSData *)key;
- (void)notPaired:(IHS_AuthorizationResult)result;
- (void)ready:(IHS_SessionInfo)info;
- (void)notReady:(IHS_StreamingResult)result;
- (void)sessionConnected;
- (void)sessionFinished;
- (void)picture:(CGSize)size;
@end

#define SELF ((__bridge CrystallStreamController *)context)

static void Log(IHS_LogLevel level, const char *tag, const char *message) {
    if (level <= IHS_LogLevelInfo) NSLog(@"[Stream] %s: %s", tag, message);
}

static void Discovered(IHS_Client *client, const IHS_HostInfo *host, void *context) {
    CrystallStreamController *me = SELF;
    IHS_HostInfo info = *host;
    OnMain(^{ [me found:info]; });
}
static void AuthProgress(IHS_Client *client, const IHS_HostInfo *host, void *context) {}
static void AuthSuccess(IHS_Client *client, const IHS_HostInfo *host, uint64_t steam, void *context) {
    CrystallStreamController *me = SELF;
    IHS_HostInfo info = *host;
    uint8_t secret[32];
    IHS_ClientGetSecretKey(client, secret);
    NSData *key = [NSData dataWithBytes:secret length:sizeof(secret)];
    OnMain(^{ [me paired:info steam:steam key:key]; });
}
static void AuthFailed(IHS_Client *client, const IHS_HostInfo *host, IHS_AuthorizationResult result, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me notPaired:result]; });
}
static void RequestProgress(IHS_Client *client, const IHS_HostInfo *host, void *context) {}
static void RequestSuccess(IHS_Client *client, const IHS_HostInfo *host, const IHS_SocketAddress *address,
                           const uint8_t *key, size_t length, void *context) {
    CrystallStreamController *me = SELF;
    IHS_SessionInfo info = {.address = *address};
    info.sessionKeyLen = MIN(length, sizeof(info.sessionKey));
    memcpy(info.sessionKey, key, info.sessionKeyLen);
    OnMain(^{ [me ready:info]; });
}
static void RequestFailed(IHS_Client *client, const IHS_HostInfo *host, IHS_StreamingResult result, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me notReady:result]; });
}
static const IHS_ClientDiscoveryCallbacks discoveryCallbacks = {.discovered = Discovered};
static const IHS_ClientAuthorizationCallbacks authorizationCallbacks = {.progress = AuthProgress, .success = AuthSuccess, .failed = AuthFailed};
static const IHS_ClientStreamingCallbacks requestCallbacks = {.progress = RequestProgress, .success = RequestSuccess, .failed = RequestFailed};

static void Configuring(IHS_Session *session, IHS_SessionConfig *config, void *context) {
    config->enableAudio = true;
    config->enableHevc = false;
}
static void Connected(IHS_Session *session, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me sessionConnected]; });
}
static void Finalized(IHS_Session *session, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me sessionFinished]; });
}
static const IHS_StreamSessionCallbacks sessionCallbacks = {.configuring = Configuring, .connected = Connected, .finalized = Finalized};

static int VideoStart(IHS_Session *session, const IHS_StreamVideoConfig *config, void *context) {
    CrystallStreamController *me = SELF;
    CGSize size = CGSizeMake(config->width, config->height);
    OnMain(^{ [me picture:size]; });
    return config->codec == IHS_StreamVideoCodecH264 ? 0 : -1;
}
static IHS_StreamVideoSubmitResult VideoSubmit(IHS_Session *session, IHS_Buffer *data, IHS_StreamVideoFrameFlag flags, void *context) {
    @autoreleasepool { return [SELF.video submit:IHS_BufferPointer(data) length:data->size]; }
}
static void VideoStop(IHS_Session *session, void *context) {}
static int VideoSize(IHS_Session *session, int width, int height, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me picture:CGSizeMake(width, height)]; });
    return 0;
}
static const IHS_StreamVideoCallbacks videoCallbacks = {.start = VideoStart, .submit = VideoSubmit, .stop = VideoStop, .setCaptureSize = VideoSize};

static int AudioStart(IHS_Session *session, const IHS_StreamAudioConfig *config, void *context) {
    @autoreleasepool { [SELF.sound start:config]; }
    return 0;
}
static int AudioSubmit(IHS_Session *session, IHS_Buffer *data, void *context) {
    @autoreleasepool { [SELF.sound submit:IHS_BufferPointer(data) length:data->size]; }
    return 0;
}
static void AudioStop(IHS_Session *session, void *context) {
    @autoreleasepool { [SELF.sound stop]; }
}
static const IHS_StreamAudioCallbacks audioCallbacks = {.start = AudioStart, .submit = AudioSubmit, .stop = AudioStop};

// The PC sends pictures of its mouse pointer: not needed, a finger is where it is
static bool Cursor(IHS_Session *session, uint64_t cursor, void *context) { return true; }
static void CursorShown(IHS_Session *session, float x, float y, void *context) {
    CrystallStreamController *me = SELF;
    CGPoint at = CGPointMake(MAX(0, MIN(1, x)), MAX(0, MIN(1, y)));
    OnMain(^{ [me cursor:YES at:at]; });
}
static void CursorHidden(IHS_Session *session, void *context) {
    CrystallStreamController *me = SELF;
    OnMain(^{ [me cursor:NO at:CGPointZero]; });
}
static const IHS_StreamInputCallbacks inputCallbacks = {.setCursor = Cursor, .deleteCursor = Cursor, .showCursor = CursorShown, .hideCursor = CursorHidden};

// Keys of USB keyboards as Windows names them
static uint8_t WindowsKey(NSInteger usb) {
    if (usb >= 4 && usb <= 29) return (uint8_t)('A' + usb - 4);
    if (usb >= 30 && usb <= 38) return (uint8_t)('1' + usb - 30);
    if (usb >= 58 && usb <= 69) return (uint8_t)(0x70 + usb - 58); // F1 to F12
    if (usb >= 89 && usb <= 97) return (uint8_t)(0x61 + usb - 89); // number pad
    static const uint8_t middle[] = { // 39 to 57
        '0', 0x0D, 0x1B, 0x08, 0x09, 0x20, 0xBD, 0xBB, 0xDB, 0xDD, 0xDC, 0xDC, 0xBA, 0xDE, 0xC0, 0xBC, 0xBE, 0xBF, 0x14};
    if (usb >= 39 && usb <= 57) return middle[usb - 39];
    static const uint8_t more[] = {0x2D, 0x24, 0x21, 0x2E, 0x23, 0x22, 0x27, 0x25, 0x28, 0x26, 0x90, 0x6F, 0x6A, 0x6D, 0x6B, 0x0D}; // 73 to 88
    if (usb >= 73 && usb <= 88) return more[usb - 73];
    if (usb == 98) return 0x60;
    if (usb == 99) return 0x6E;
    static const uint8_t held[] = {0xA2, 0xA0, 0xA4, 0x5B, 0xA3, 0xA1, 0xA5, 0x5C}; // 224 to 231
    return usb >= 224 && usb <= 231 ? held[usb - 224] : 0;
}

@implementation CrystallStreamController

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAllButUpsideDown; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return connected; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return connected ? UIRectEdgeAll : UIRectEdgeNone; }

- (UILabel *)label:(UIFontTextStyle)style weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.font = [UIFont systemFontOfSize:[UIFontDescriptor preferredFontDescriptorWithTextStyle:style].pointSize weight:weight];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

- (UIButton *)button:(NSString *)title image:(NSString *)image filled:(BOOL)filled action:(void (^)(void))action {
    UIButtonConfiguration *configuration = filled ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    configuration.title = title;
    configuration.image = [UIImage systemImageNamed:image];
    configuration.imagePadding = 8;
    configuration.buttonSize = UIButtonConfigurationSizeLarge;
    configuration.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    return [UIButton buttonWithConfiguration:configuration primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = UIColor.blackColor;
    self.view.multipleTouchEnabled = YES;
    fingers = [NSMutableSet new];
    keys = [NSMutableSet new];
    pointer = CGPointMake(0.5, 0.5);
    self.cursorShown = YES;
    self.store = [CSStore new];
    self.sound = [CSSound new];
    hosts = [NSMutableArray new];
    known = [NSMutableSet new];
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    oldCategory = audio.category;
    oldOptions = audio.categoryOptions;

    self.video = [[CSVideoView alloc] initWithFrame:self.view.bounds];
    self.pad = [[CSPadView alloc] initWithFrame:self.view.bounds];
    for (UIView *view in @[self.video, self.pad]) {
        view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        view.hidden = YES;
        [self.view addSubview:view];
    }

    __weak CrystallStreamController *weakSelf = self;
    self.heading = [self label:UIFontTextStyleTitle2 weight:UIFontWeightBold color:UIColor.labelColor];
    self.message = [self label:UIFontTextStyleBody weight:UIFontWeightRegular color:UIColor.secondaryLabelColor];
    self.pin = [self label:UIFontTextStyleBody weight:UIFontWeightBold color:UIColor.labelColor];
    self.pin.font = [UIFont monospacedDigitSystemFontOfSize:60 weight:UIFontWeightBold];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.list = [UIStackView new];
    self.list.axis = UILayoutConstraintAxisVertical;
    self.list.spacing = 10;
    self.addressButton = [self button:T(@"address") image:@"network" filled:NO action:^{ [weakSelf askAddress]; }];
    self.againButton = [self button:T(@"again") image:@"arrow.clockwise" filled:YES action:^{ [weakSelf search]; }];
    UIButton *back = [self button:T(@"back") image:@"chevron.left" filled:NO action:^{ [weakSelf leave]; }];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.tv" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightRegular]]];
    icon.contentMode = UIViewContentModeCenter;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        icon, self.heading, self.message, self.pin, self.spinner, self.list, self.againButton, self.addressButton, back]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [self.view addSubview:scroll];
    self.card = scroll;
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *middle = [stack.centerYAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerYAnchor];
    middle.priority = UILayoutPriorityDefaultLow;
    NSLayoutConstraint *width = [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-48];
    width.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintGreaterThanOrEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [scroll.contentLayoutGuide.heightAnchor constraintGreaterThanOrEqualToAnchor:scroll.frameLayoutGuide.heightAnchor],
        [scroll.contentLayoutGuide.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [stack.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:460], width, middle,
    ]];

    self.arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"cursorarrow"]];
    self.arrow.tintColor = UIColor.whiteColor;
    self.arrow.layer.shadowOpacity = 1;
    self.arrow.layer.shadowRadius = 1.5;
    self.arrow.layer.shadowOffset = CGSizeZero;
    self.arrow.hidden = YES;
    [self.view addSubview:self.arrow];
    self.typing = [CSTyping new];
    self.typing.text = ^(NSString *text) {
        CrystallStreamController *me = weakSelf;
        if (me.playing) [me sendText:text];
    };
    self.typing.key = ^(NSInteger code) { [weakSelf tapKey:code]; };
    [self.view addSubview:self.typing];

    UIButtonConfiguration *menu = [UIButtonConfiguration grayButtonConfiguration];
    menu.image = [UIImage systemImageNamed:@"ellipsis"];
    menu.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    self.menuButton = [UIButton buttonWithConfiguration:menu primaryAction:nil];
    self.menuButton.accessibilityLabel = T(@"menu");
    self.menuButton.showsMenuAsPrimaryAction = YES;
    self.menuButton.alpha = 0.6;
    self.menuButton.hidden = YES;
    self.menuButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.menuButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.menuButton.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [self.menuButton.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [self.menuButton.widthAnchor constraintEqualToConstant:52], [self.menuButton.heightAnchor constraintEqualToConstant:44],
    ]];

    [self prepareStartup];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ IHS_Init(); });
    [self search];
}

- (void)say:(NSString *)heading message:(NSString *)message busy:(BOOL)waiting {
    self.heading.text = heading;
    self.message.text = message;
    self.message.hidden = !message.length;
    self.pin.hidden = YES;
    self.list.hidden = YES;
    self.addressButton.hidden = YES;
    self.againButton.hidden = waiting;
    self.spinner.hidden = !waiting;
    if (waiting) [self.spinner startAnimating];
    else [self.spinner stopAnimating];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.heading);
}

#pragma mark Finding the PC

- (void)search {
    if (self.wire) {
        [self openWire];
        return;
    }
    if (leaving || session) return;
    busy = NO;
    [hosts removeAllObjects];
    [known removeAllObjects];
    [self say:T(@"search") message:T(@"search.note") busy:YES];
    self.list.hidden = NO;
    self.addressButton.hidden = NO;
    [self showHosts];
    if (!client) {
        NSString *name = [NSString stringWithFormat:@"Crystall (%@)", UIDevice.currentDevice.model];
        IHS_ClientConfig config = {.deviceId = strtoull([self.store.values[@"device"] UTF8String], NULL, 10),
                                   .secretKey = [self.store.values[@"key"] bytes], .deviceName = name.UTF8String};
        client = IHS_ClientCreate(&config);
        IHS_ClientSetLogFunction(client, Log);
        IHS_ClientSetDiscoveryCallbacks(client, &discoveryCallbacks, (__bridge void *)self);
        IHS_ClientSetAuthorizationCallbacks(client, &authorizationCallbacks, (__bridge void *)self);
        IHS_ClientSetStreamingCallbacks(client, &requestCallbacks, (__bridge void *)self);
    }
    [searchTimer invalidate];
    __weak CrystallStreamController *weakSelf = self;
    searchTimer = [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *timer) { [weakSelf askEverybody]; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{ [weakSelf askEverybody]; });
}

static BOOL Address(NSString *text, IHS_SocketAddress *address) {
    struct in_addr ip;
    if (!text.length || inet_pton(AF_INET, text.UTF8String, &ip) != 1) return NO;
    *address = (IHS_SocketAddress){.port = 27036};
    address->ip.v4.family = IHS_IPAddressFamilyIPv4;
    memcpy(address->ip.v4.data, &ip, 4);
    return YES;
}

// A message to everybody in the network needs a permission of Apple's that sideloaded apps can't have.
// So each address of the network is asked by itself, the PCs from before first.
- (void)askEverybody {
    IHS_Client *asking = client;
    if (!asking || busy) return;
    NSMutableArray<NSString *> *addresses = [NSMutableArray new];
    for (NSDictionary *pc in self.store.pcs.allValues) if (pc[@"ip"]) [addresses addObject:pc[@"ip"]];
    if (self.store.values[@"typed"]) [addresses addObject:self.store.values[@"typed"]];
    struct ifaddrs *all = NULL;
    if (getifaddrs(&all) == 0) {
        for (struct ifaddrs *i = all; i; i = i->ifa_next) {
            if (!i->ifa_addr || !i->ifa_netmask || i->ifa_addr->sa_family != AF_INET || !(i->ifa_flags & IFF_UP) ||
                strncmp(i->ifa_name, "en", 2) != 0) continue; // Wi-Fi and cable
            uint32_t own = ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
            uint32_t mask = ntohl(((struct sockaddr_in *)i->ifa_netmask)->sin_addr.s_addr);
            if (~mask > 1023) mask = 0xffffff00; // a very large network: only the part around this device
            for (uint32_t n = 1; n < ~mask; n++) {
                uint32_t ip = (own & mask) | n;
                if (ip == own) continue;
                [addresses addObject:[NSString stringWithFormat:@"%u.%u.%u.%u", ip >> 24, ip >> 16 & 255, ip >> 8 & 255, ip & 255]];
            }
        }
        freeifaddrs(all);
    }
    // In small groups on the main thread, which is also the one that closes the client
    [self ask:addresses from:0];
}

- (void)ask:(NSArray<NSString *> *)addresses from:(NSUInteger)first {
    if (!client || busy || first >= addresses.count) return;
    NSUInteger end = MIN(first + 32, addresses.count);
    for (NSUInteger i = first; i < end; i++) {
        IHS_SocketAddress address;
        if (Address(addresses[i], &address)) AskHost(client, &address);
    }
    __weak CrystallStreamController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [weakSelf ask:addresses from:end]; });
}

- (void)found:(IHS_HostInfo)info {
    if (busy || leaving || session || info.address.ip.family != IHS_IPAddressFamilyIPv4) return;
    NSString *key = [NSString stringWithFormat:@"%llu", info.clientId];
    if ([known containsObject:key]) return;
    [known addObject:key];
    [hosts addObject:[NSValue valueWithBytes:&info objCType:@encode(IHS_HostInfo)]];
    // The PC of last time: straight on
    if ([self.store.values[@"last"] isEqual:key] && self.store.pcs[key]) [self choose:info];
    else [self showHosts];
}

- (void)showHosts {
    for (UIView *view in self.list.arrangedSubviews) [view removeFromSuperview];
    __weak CrystallStreamController *weakSelf = self;
    for (NSValue *value in hosts) {
        IHS_HostInfo info;
        [value getValue:&info size:sizeof(info)];
        [self.list addArrangedSubview:[self button:@(info.hostname) image:@"desktopcomputer" filled:YES action:^{ [weakSelf choose:info]; }]];
    }
    if (hosts.count) {
        self.heading.text = T(@"choose");
        self.message.text = T(@"choose.note");
    }
}

- (void)askAddress {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:T(@"address") message:T(@"address.note") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"192.168.0.10";
        field.text = self.store.values[@"typed"];
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:T(@"connect") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        IHS_SocketAddress address;
        if (!Address(text, &address)) return;
        self.store.values[@"typed"] = text;
        [self.store save];
        [self search];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Pairing and starting

- (NSString *)hostKey { return [NSString stringWithFormat:@"%llu", host.clientId]; }

- (void)choose:(IHS_HostInfo)info {
    if (busy || leaving) return;
    busy = YES;
    [searchTimer invalidate];
    host = info;
    steamID = strtoull([self.store.pcs[self.hostKey][@"steam"] UTF8String] ?: "0", NULL, 10);
    if (steamID) [self request:nil];
    else [self pair];
}

// Steam agrees on a key of its own with each PC. A PC paired without one knows Crystall's
- (NSData *)hostSecret {
    NSData *key = self.store.pcs[self.hostKey][@"key"];
    return [key isKindOfClass:NSData.class] && key.length == 32 ? key : self.store.values[@"key"];
}

- (void)pair {
    NSString *code = [NSString stringWithFormat:@"%04u", arc4random_uniform(10000)];
    [self say:T(@"pair") message:[NSString stringWithFormat:T(@"pair.note"), @(host.hostname)] busy:YES];
    self.pin.text = code;
    self.pin.hidden = NO;
    if (client) IHS_ClientSetSecretKey(client, [self.store.values[@"key"] bytes]);
    if (!client || !IHS_ClientAuthorizationRequest(client, &host, code.UTF8String)) [self notPaired:IHS_AuthorizationFailed];
}

- (void)paired:(IHS_HostInfo)info steam:(uint64_t)steam key:(NSData *)key {
    if (leaving || session) return;
    steamID = steam;
    char ip[INET_ADDRSTRLEN] = "";
    inet_ntop(AF_INET, info.address.ip.v4.data, ip, sizeof(ip));
    self.store.pcs[self.hostKey] = [@{@"steam": [NSString stringWithFormat:@"%llu", steam], @"ip": @(ip), @"key": key} mutableCopy];
    [self.store save];
    [self request:nil];
}

- (void)notPaired:(IHS_AuthorizationResult)result {
    if (leaving || session) return;
    NSString *why = result == IHS_AuthorizationDenied || result == IHS_AuthorizationCanceled ? T(@"error.denied")
        : result == IHS_AuthorizationNotLoggedIn || result == IHS_AuthorizationOffline ? T(@"error.login")
        : result == IHS_AuthorizationTimedOut ? T(@"error.timeout")
        : result == IHS_AuthorizationFailed ? T(@"error.code")
        : [NSString stringWithFormat:T(@"error.other"), (int)result];
    [self say:T(@"failed") message:why busy:NO];
}

- (void)request:(NSString *)code {
    if (!client) return;
    [self say:[NSString stringWithFormat:T(@"start"), @(host.hostname)] message:T(@"start.note") busy:YES];
    CrystallStreamGame = strtoull(self.game.UTF8String, NULL, 10);
    ReadPictureSettings();
    IHS_StreamingRequest request = {.streamingEnable = {true, true, true},
                                    .maxResolution = {CrystallStreamWidth, CrystallStreamHeight}, .audioChannelCount = 2,
                                    .streamingInterface = [self.game isEqualToString:@"library"] ? IHS_StreamInterfaceBigPicture
                                        : [self.game isEqualToString:@"desktop"] ? IHS_StreamInterfaceDesktop : IHS_StreamInterfaceDefault};
    if (code) strlcpy(request.pin, code.UTF8String, sizeof(request.pin));
    IHS_ClientSetSecretKey(client, self.hostSecret.bytes);
    if (!IHS_ClientStreamingRequest(client, &host, &request)) {
        // The request before is just ending
        __weak CrystallStreamController *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            CrystallStreamController *me = weakSelf;
            if (me && !me->leaving && !me->session && me->busy) [me request:code];
        });
    }
}

- (void)notReady:(IHS_StreamingResult)result {
    if (leaving || session) return;
    if (result == IHS_StreamingUnauthorized) { // the PC forgot this device
        [self.store.pcs removeObjectForKey:self.hostKey];
        [self.store save];
        [self pair];
        return;
    }
    if (result == IHS_StreamingPINRequired) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:T(@"code") message:T(@"code.note") preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.keyboardType = UIKeyboardTypeNumberPad;
            field.secureTextEntry = YES;
        }];
        [alert addAction:[UIAlertAction actionWithTitle:T(@"cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { [self search]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:T(@"connect") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self request:alert.textFields.firstObject.text];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    NSString *why;
    switch (result) {
        case IHS_StreamingScreenLocked: why = T(@"error.locked"); break;
        case IHS_StreamingBusy:
        case IHS_StreamingInProgress: why = T(@"error.busy"); break;
        case IHS_StreamingDisabled: why = T(@"error.disabled"); break;
        case IHS_StreamingGameLaunchFailed: why = T(@"error.game"); break;
        case IHS_StreamingTimeout: why = T(@"error.timeout"); break;
        default: why = [NSString stringWithFormat:T(@"error.other"), (int)result];
    }
    // Next time ask which PC again
    [self.store.values removeObjectForKey:@"last"];
    [self.store save];
    [self say:T(@"failed") message:why busy:NO];
}

#pragma mark Playing

- (void)closeClient {
    [searchTimer invalidate];
    IHS_Client *closing = client;
    client = NULL;
    if (!closing) return;
    InBackground(^{
        IHS_ClientStop(closing);
        IHS_ClientThreadedJoin(closing);
        IHS_ClientDestroy(closing);
        (void)self; // the client calls back into this screen until here
    });
}

// The page is loaded early, so that it can start at once
- (void)prepareStartup {
    if ([NSUserDefaults.standardUserDefaults integerForKey:@"crystall.stream.startup"] == 2) return; // 2: off
    if (UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsVoiceOverRunning()) return;
    NSURL *page = [NSBundle.mainBundle URLForResource:@"stream-startup" withExtension:@"html"];
    NSURL *sound = [NSBundle.mainBundle URLForResource:@"stream-startup" withExtension:@"wav"];
    if (!page) return;
    UIView *cover = [[UIView alloc] initWithFrame:self.view.bounds];
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.backgroundColor = UIColor.blackColor;
    cover.hidden = YES;
    WKWebView *web = [[WKWebView alloc] initWithFrame:cover.bounds configuration:[WKWebViewConfiguration new]];
    web.autoresizingMask = cover.autoresizingMask;
    web.opaque = NO;
    web.backgroundColor = web.scrollView.backgroundColor = UIColor.blackColor;
    web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    web.userInteractionEnabled = NO;
    [cover addSubview:web];
    [cover addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(skipStartup)]];
    [self.view addSubview:cover];
    [web loadFileURL:page allowingReadAccessToURL:page];
    self.startup = cover;
    self.startupPage = web;
    if (sound) self.startupSound = [[AVAudioPlayer alloc] initWithContentsOfURL:sound error:nil];
}

- (void)playStartup {
    if (!self.startup) return;
    NSInteger number = ++self.startupNumber;
    self.startupBegan = CACurrentMediaTime();
    self.sound.quiet = YES;
    self.startup.alpha = 0;
    self.startup.hidden = NO;
    [UIView animateWithDuration:0.2 animations:^{ self.startup.alpha = 1; }];
    [self runStartup:number tries:20];
}

- (void)runStartup:(NSInteger)number tries:(int)tries {
    if (self.startup.hidden || self.startupNumber != number) return;
    __weak CrystallStreamController *weakSelf = self;
    [self.startupPage evaluateJavaScript:@"play(); 1" completionHandler:^(id result, NSError *error) {
        CrystallStreamController *me = weakSelf;
        if (!me || me.startup.hidden || me.startupNumber != number) return;
        if (error) { // the page is still loading, or it is not there: then no startup
            if (!tries) [me endStartup];
            else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ [weakSelf runStartup:number tries:tries - 1]; });
            return;
        }
        me.startupBegan = CACurrentMediaTime();
        me.startupSound.currentTime = 0;
        me.startupSound.volume = 1;
        [me.startupSound play];
    }];
}

// The stream runs behind it. Big Picture begins with Steam's own startup, about five seconds long
- (void)endStartupSoon {
    if (!self.startup || self.startup.hidden) return;
    NSInteger number = self.startupNumber;
    NSTimeInterval shown = CACurrentMediaTime() - self.startupBegan, wait = MAX([self.game isEqualToString:@"library"] ? 5 : 0.6, 3.3 - shown);
    __weak CrystallStreamController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weakSelf.startupNumber == number) [weakSelf endStartup];
    });
}

- (void)endStartup {
    if (!self.startup || self.startup.hidden) return;
    NSInteger number = ++self.startupNumber;
    [self.sound fadeIn];
    [self.startupSound setVolume:0 fadeDuration:1.2];
    [UIView animateWithDuration:0.6 animations:^{ self.startup.alpha = 0; } completion:^(BOOL finished) {
        if (self.startupNumber != number) return;
        self.startup.hidden = YES;
        [self.startupPage evaluateJavaScript:@"stop()" completionHandler:nil];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.startupNumber == number) [self.startupSound stop];
    });
}

- (void)skipStartup {
    if (connected) [self endStartup];
}

- (void)ready:(IHS_SessionInfo)info {
    if (leaving || session) return;
    self.store.values[@"last"] = self.hostKey;
    [self.store save];
    [self closeClient];
    info.steamId = steamID;
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback error:nil];
    [audio setActive:YES error:nil];
    [self playStartup];

    IHS_ClientConfig config = {.deviceId = strtoull([self.store.values[@"device"] UTF8String], NULL, 10),
                               .secretKey = self.hostSecret.bytes, .deviceName = "Crystall"};
    void *context = (__bridge void *)self;
    connected = ending = NO;
    session = IHS_SessionCreate(&config, &info);
    IHS_SessionSetLogFunction(session, Log);
    IHS_SessionSetSessionCallbacks(session, &sessionCallbacks, context);
    IHS_SessionSetVideoCallbacks(session, &videoCallbacks, context);
    IHS_SessionSetAudioCallbacks(session, &audioCallbacks, context);
    IHS_SessionSetInputCallbacks(session, &inputCallbacks, context);
    provider = PadProviderCreate();
    IHS_SessionHIDAddProvider(session, provider);
    IHS_SessionConnect(session);
    __weak CrystallStreamController *weakSelf = self;
    connectTimer = [NSTimer scheduledTimerWithTimeInterval:20 repeats:NO block:^(NSTimer *timer) { [weakSelf endSession]; }];
}

- (void)picture:(CGSize)size {
    if (size.width > 0 && size.height > 0) pictureSize = size;
}

- (void)sessionConnected {
    if ((!session && !wireOpen) || ending) return;
    connected = YES;
    [connectTimer invalidate];
    self.card.hidden = YES;
    self.video.hidden = NO;
    self.menuButton.hidden = NO;
    // The desktop has nothing for a gamepad
    self.touch = [self.game isEqualToString:@"desktop"] ? CSTouchMouse : CSTouchAutomatic;
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    [self endStartupSoon];
    link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    if (self.wire) return;
    // The gamepad is offered until the PC takes it, also after it let go of it when a game starts
    IHS_SessionHIDNotifyDeviceChange(session);
    __weak CrystallStreamController *weakSelf = self;
    padTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        CrystallStreamController *me = weakSelf;
        if (me && me->session && !me->ending && !PadOpened()) IHS_SessionHIDNotifyDeviceChange(me->session);
    }];
}

static float Stronger(float a, float b) { return fabsf(a) >= fabsf(b) ? a : b; }

- (void)tick {
    if (self.playing) [self takeKeyboardAndMouse];
    PadState state = self.pad.state;
    BOOL any = NO;
    for (GCController *controller in GCController.controllers) {
        GCExtendedGamepad *g = controller.extendedGamepad;
        if (!g) continue;
        any = YES;
        state.lx = Stronger(state.lx, g.leftThumbstick.xAxis.value);
        state.ly = Stronger(state.ly, g.leftThumbstick.yAxis.value);
        state.rx = Stronger(state.rx, g.rightThumbstick.xAxis.value);
        state.ry = Stronger(state.ry, g.rightThumbstick.yAxis.value);
        state.lt = MAX(state.lt, g.leftTrigger.value);
        state.rt = MAX(state.rt, g.rightTrigger.value);
        const BOOL down[] = {
            g.buttonA.pressed, g.buttonB.pressed, g.buttonX.pressed, g.buttonY.pressed, g.buttonOptions.pressed, g.buttonHome.pressed,
            g.buttonMenu.pressed, g.leftThumbstickButton.pressed, g.rightThumbstickButton.pressed, g.leftShoulder.pressed,
            g.rightShoulder.pressed, g.dpad.up.pressed, g.dpad.down.pressed, g.dpad.left.pressed, g.dpad.right.pressed};
        for (size_t i = 0; i < sizeof(down) / sizeof(*down); i++) if (down[i]) state.buttons |= 1u << i;
    }
    if (self.wire) [self wirePad:state];
    else PadSet(state);
    any |= takenKeyboard != nil || takenMouse != nil;
    BOOL hidden = !self.pad.editing && (self.touch == CSTouchMouse || self.touch == CSTouchOff || (self.touch == CSTouchAutomatic && any) || self.mouseOn);
    if (self.pad.hidden != hidden) self.pad.hidden = hidden;
}

- (void)setTouch:(CSTouch)touch {
    _touch = touch;
    __weak CrystallStreamController *weakSelf = self;
    UIAction *(^choice)(NSString *, NSString *, CSTouch) = ^(NSString *title, NSString *image, CSTouch to) {
        UIAction *action = [UIAction actionWithTitle:T(title) image:[UIImage systemImageNamed:image] identifier:nil
                                             handler:^(UIAction *a) { weakSelf.touch = to; }];
        action.state = to == touch ? UIMenuElementStateOn : UIMenuElementStateOff;
        return action;
    };
    UIAction *stop = [UIAction actionWithTitle:T(@"stop") image:[UIImage systemImageNamed:@"xmark"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf leave]; }];
    stop.attributes = UIMenuElementAttributesDestructive;
    if (touch != CSTouchMouse) {
        [self fingerButton:NO];
        twoFingers = NO;
    }
    UIAction *type = [UIAction actionWithTitle:T(@"keyboard") image:[UIImage systemImageNamed:@"keyboard"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf.typing becomeFirstResponder]; }];
    UIAction *move = [UIAction actionWithTitle:T(@"buttons") image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil
                                       handler:^(UIAction *a) {
        weakSelf.pad.hidden = NO;
        weakSelf.pad.editing = YES;
    }];
    NSMutableArray *first = [NSMutableArray arrayWithObjects:type, move, nil];
    if (self.wire) {
        UIAction *escape = [UIAction actionWithTitle:@"Esc" image:[UIImage systemImageNamed:@"escape"] identifier:nil handler:^(UIAction *a) { [weakSelf tapKey:41]; }];
        UIAction *dark = [UIAction actionWithTitle:T(@"device.dark") image:[UIImage systemImageNamed:@"moon"] identifier:nil handler:^(UIAction *a) {
            CrystallStreamController *me = weakSelf;
            if (!me) return;
            me->wireDark = !me->wireDark;
            [me.wire input:(const uint8_t[]) {10, me->wireDark} length:2];
            [me setTouch:me->_touch]; // shows it in the menu
        }];
        dark.state = wireDark ? UIMenuElementStateOn : UIMenuElementStateOff;
        [first insertObject:escape atIndex:1];
        [first addObject:dark];
    }
    self.menuButton.menu = [UIMenu menuWithChildren:@[
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:first],
        [UIMenu menuWithTitle:T(@"touch") image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
            choice(@"touch.auto", @"wand.and.stars", CSTouchAutomatic), choice(@"touch.pad", @"gamecontroller", CSTouchPad),
            choice(@"touch.mouse", @"cursorarrow", CSTouchMouse), choice(@"touch.off", @"eye.slash", CSTouchOff)]],
        stop]];
}

// Where a point of this screen is in the PC's picture, 0 to 1
- (CGPoint)inPicture:(CGPoint)point {
    CGSize size = pictureSize.width > 0 ? pictureSize : CGSizeMake(16, 9);
    CGRect picture = AVMakeRectWithAspectRatioInsideRect(size, self.view.bounds);
    return CGPointMake(MAX(0, MIN(1, (point.x - picture.origin.x) / picture.size.width)),
                       MAX(0, MIN(1, (point.y - picture.origin.y) / picture.size.height)));
}

// A finger as the PC's mouse: tap and drag are the left button, two fingers tap for the right one and turn the wheel
- (void)mouse:(UITouch *)touch {
    pointer = [self inPicture:[touch locationInView:self.view]];
    [self sendPlace];
}

- (BOOL)playing { return (session || wireOpen) && connected && !ending; }
// Minecraft Java's menus are made for a mouse: a finger is one while they are open
- (BOOL)mouseOn { return self.playing && (self.touch == CSTouchMouse || (self.wire.java && self.touch == CSTouchAutomatic && self.cursorShown)); }

- (void)fingerButton:(BOOL)down {
    if (fingerDown == down) return;
    fingerDown = down;
    if (!self.playing) return;
    [self sendButton:fingerSide down:down];
}

static CGPoint Middle(NSSet<UITouch *> *touches, UIView *view) {
    CGPoint sum = CGPointZero;
    for (UITouch *touch in touches) {
        CGPoint point = [touch locationInView:view];
        sum.x += point.x / touches.count;
        sum.y += point.y / touches.count;
    }
    return sum;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [fingers unionSet:touches];
    if (!self.mouseOn) return;
    if (fingers.count > 1) {
        fingerWaits++;
        if (!twoFingers) {
            [self fingerButton:NO];
            twoFingers = YES;
            twoMoved = fingers.count > 2;
        }
        twoAt = Middle(fingers, self.view);
        return;
    }
    UITouch *touch = touches.anyObject;
    [self mouse:touch];
    fingerAt = [touch locationInView:self.view];
    // The other button of a mouse or trackpad that iPadOS did not hand over completely
    fingerSide = event.buttonMask & UIEventButtonMaskSecondary ? IHS_MOUSE_BUTTON_RIGHT : IHS_MOUSE_BUTTON_LEFT;
    // A second finger may be on its way
    NSInteger wait = ++fingerWaits;
    __weak CrystallStreamController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        CrystallStreamController *me = weakSelf;
        if (me && me->fingerWaits == wait && me.mouseOn) [me fingerButton:YES];
    });
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.mouseOn) return;
    if (twoFingers) {
        CGPoint at = Middle(fingers, self.view);
        const CGFloat step = 24;
        while (fabs(at.y - twoAt.y) >= step) {
            BOOL up = at.y > twoAt.y; // the page follows the fingers
            twoAt.y += up ? step : -step;
            twoMoved = YES;
            [self sendWheel:up];
        }
        return;
    }
    UITouch *touch = touches.anyObject;
    CGPoint at = [touch locationInView:self.view];
    if (!fingerDown) {
        if (hypot(at.x - fingerAt.x, at.y - fingerAt.y) < 6) return;
        fingerWaits++;
        [self fingerButton:YES];
    }
    [self mouse:touch];
}

- (void)lift:(NSSet<UITouch *> *)touches cancelled:(BOOL)cancelled {
    [fingers minusSet:touches];
    if (twoFingers) {
        if (fingers.count) {
            twoAt = Middle(fingers, self.view);
            return;
        }
        twoFingers = NO;
        if (cancelled || twoMoved || !self.mouseOn) return;
        [self sendButton:IHS_MOUSE_BUTTON_RIGHT down:YES];
        [self sendButton:IHS_MOUSE_BUTTON_RIGHT down:NO];
        return;
    }
    fingerWaits++;
    if (self.mouseOn && !cancelled) {
        [self mouse:touches.anyObject];
        [self fingerButton:YES];
    }
    [self fingerButton:NO];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self lift:touches cancelled:NO]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self lift:touches cancelled:YES]; }

#pragma mark Keyboard and mouse connected to this device

- (BOOL)prefersPointerLocked { return connected && GCMouse.current != nil; }

- (BOOL)pointerLocked { return self.view.window.windowScene.pointerLockState.locked; }

- (void)key:(NSInteger)code down:(BOOL)down {
    // The numbers are the same: what USB keyboards send
    if (!self.playing || code < 4 || code > 231) return;
    NSNumber *key = @(code);
    if ([keys containsObject:key] == down) return;
    if (down) {
        [keys addObject:key];
        if (self.wire) [self wireKey:WindowsKey(code) down:YES];
        else IHS_SessionSendKeyDown(session, (uint32_t)code);
    } else {
        [keys removeObject:key];
        if (self.wire) [self wireKey:WindowsKey(code) down:NO];
        else IHS_SessionSendKeyUp(session, (uint32_t)code);
    }
}

- (void)tapKey:(NSInteger)code {
    [self key:code down:YES];
    __weak CrystallStreamController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [weakSelf key:code down:NO]; });
}

- (void)moveMouse:(CGPoint)by {
    if (!self.playing || !self.pointerLocked) return;
    if (!self.cursorShown) {
        // A game looks around with it
        restX += by.x;
        restY -= by.y;
        int dx = (int)restX, dy = (int)restY;
        restX -= dx;
        restY -= dy;
        if (dx || dy) [self sendMove:dx by:dy];
        return;
    }
    CGSize size = pictureSize.width > 0 ? pictureSize : CGSizeMake(1920, 1080);
    pointer.x = MAX(0, MIN(1, pointer.x + by.x / size.width));
    pointer.y = MAX(0, MIN(1, pointer.y - by.y / size.height));
    [self sendPlace];
    [self placeArrow];
}

- (void)mouseButton:(IHS_StreamInputMouseButton)button down:(BOOL)down {
    if (!self.playing || (down && !self.pointerLocked)) return;
    [self sendButton:button down:down];
}

// iPadOS hides its own pointer while the PC has the mouse
- (void)placeArrow {
    self.arrow.hidden = !(self.playing && self.cursorShown && self.pointerLocked);
    if (self.arrow.hidden) return;
    CGSize size = pictureSize.width > 0 ? pictureSize : CGSizeMake(16, 9);
    CGRect picture = AVMakeRectWithAspectRatioInsideRect(size, self.view.bounds);
    CGRect frame = self.arrow.frame;
    frame.origin = CGPointMake(picture.origin.x + pointer.x * picture.size.width, picture.origin.y + pointer.y * picture.size.height);
    self.arrow.frame = frame;
}

- (void)cursor:(BOOL)shown at:(CGPoint)at {
    self.cursorShown = shown;
    if (shown && !(self.wire && fingers.count)) pointer = at;
    if (!self.mouseOn) [self fingerButton:NO];
    [self placeArrow];
}

// They can come and go at any time
- (void)takeKeyboardAndMouse {
    __weak CrystallStreamController *weakSelf = self;
    GCKeyboard *keyboard = GCKeyboard.coalescedKeyboard;
    if (keyboard != takenKeyboard) {
        takenKeyboard.keyboardInput.keyChangedHandler = nil;
        takenKeyboard = keyboard;
        keyboard.handlerQueue = dispatch_get_main_queue();
        keyboard.keyboardInput.keyChangedHandler = ^(GCKeyboardInput *input, GCControllerButtonInput *key, GCKeyCode code, BOOL pressed) {
            [weakSelf key:code down:pressed];
        };
        if (!keyboard) [self releaseKeys];
    }
    GCMouse *mouse = GCMouse.current;
    if (mouse == takenMouse) return;
    [self dropMouse];
    takenMouse = mouse;
    [self setNeedsUpdateOfPrefersPointerLocked];
    if (!mouse) return;
    mouse.handlerQueue = dispatch_get_main_queue();
    GCMouseInput *input = mouse.mouseInput;
    input.mouseMovedHandler = ^(GCMouseInput *m, float dx, float dy) { [weakSelf moveMouse:CGPointMake(dx, dy)]; };
    input.leftButton.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL down) { [weakSelf mouseButton:IHS_MOUSE_BUTTON_LEFT down:down]; };
    input.rightButton.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL down) { [weakSelf mouseButton:IHS_MOUSE_BUTTON_RIGHT down:down]; };
    input.middleButton.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL down) { [weakSelf mouseButton:IHS_MOUSE_BUTTON_MIDDLE down:down]; };
    input.scroll.yAxis.valueChangedHandler = ^(GCControllerAxisInput *axis, float value) {
        CrystallStreamController *me = weakSelf;
        if (!me.playing || !me.pointerLocked || value == 0) return;
        [me sendWheel:value > 0];
    };
}

- (void)releaseKeys {
    for (NSNumber *key in keys.allObjects) [self key:key.integerValue down:NO];
    [keys removeAllObjects];
}

- (void)dropMouse {
    GCMouseInput *input = takenMouse.mouseInput;
    input.mouseMovedHandler = nil;
    input.leftButton.pressedChangedHandler = input.rightButton.pressedChangedHandler = input.middleButton.pressedChangedHandler = nil;
    input.scroll.yAxis.valueChangedHandler = nil;
    takenMouse = nil;
}

- (void)dropKeyboardAndMouse {
    [self releaseKeys];
    takenKeyboard.keyboardInput.keyChangedHandler = nil;
    takenKeyboard = nil;
    [self dropMouse];
    [self.typing resignFirstResponder];
    [fingers removeAllObjects];
    fingerDown = twoFingers = NO;
    self.cursorShown = YES;
    self.arrow.hidden = YES;
    [self setNeedsUpdateOfPrefersPointerLocked];
}

#pragma mark Another iPhone or iPad

- (void)openWire {
    if (leaving || wireOpen) return;
    wireOpen = YES;
    connected = ending = wireDark = NO;
    wireHeld = [NSMutableSet new];
    [self say:[NSString stringWithFormat:T(@"start"), self.wireName] message:T(@"device.note") busy:YES];
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback error:nil];
    [audio setActive:YES error:nil];
    [self playStartup];
    IHS_StreamAudioConfig sound = {.channels = 2};
    if (!self.wire.java) [self.sound start:&sound];
    ReadPictureSettings();
    // Only used while the other screen is black: a Minecraft that fits this one
    CGSize screen = self.view.bounds.size;
    double wide = MAX(screen.width, screen.height), tall = MAX(MIN(screen.width, screen.height), 1), part = MIN(1280 / wide, 720 / tall);
    NSDictionary *wish = @{@"width": @(MIN(CrystallStreamWidth, 1920)), @"height": @(MIN(CrystallStreamHeight, 1200)), @"framerate": @(MIN(CrystallStreamRate, 60)),
        @"kilobits": @(MIN(CrystallStreamKbps, 40000)), @"sound": self.wire.java ? @0 : @1, @"both": @0, @"anew": @10,
        @"gameWidth": @((int)(wide * part) & ~7), @"gameHeight": @((int)(tall * part) & ~7)};
    __weak CrystallStreamController *weakSelf = self;
    CSVideoView *video = self.video;
    __block CGSize last = CGSizeZero;
    [self.wire openWith:wish picture:^(const uint8_t *data, size_t length) {
        IHS_StreamVideoSubmitResult result = [video submit:data length:length];
        CrystallStreamController *me = weakSelf;
        if (!me) return;
        CFTimeInterval now = CACurrentMediaTime();
        if (result != IHS_StreamVideoSubmitOK && now - me->wireAsked > 0.3) {
            me->wireAsked = now;
            [me.wire input:(const uint8_t[]) {6} length:1]; // a picture that stands alone, please
        }
        CGSize size = video.size;
        if (CGSizeEqualToSize(size, last)) return;
        BOOL first = last.width == 0;
        last = size;
        OnMain(^{
            [me picture:size];
            if (first) [me sessionConnected];
        });
    } sound:^(const uint8_t *data, size_t length) { [weakSelf.sound submitPlain:data length:length]; }
    pointer:^(BOOL shown, float x, float y) {
        CGPoint at = CGPointMake(MAX(0, MIN(1, x)), MAX(0, MIN(1, y)));
        OnMain(^{ [weakSelf cursor:shown at:at]; });
    } over:^(NSString *why) { OnMain(^{ [weakSelf wireOver:why]; }); }];
}

- (void)wireOver:(NSString *)why {
    if (!wireOpen) return;
    BOOL played = connected;
    [self dropKeyboardAndMouse];
    wireOpen = connected = NO;
    [link invalidate];
    link = nil;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self.sound stop];
    [self sessionClosed:played];
    if (!leaving && (why.length || !played)) self.message.text = why.length ? why : T(@"device.error");
}

- (void)wireKey:(uint8_t)key down:(BOOL)down {
    if (key) [self.wire input:(const uint8_t[]) {1, key, down} length:3];
}

- (void)wireTwo:(uint8_t)kind a:(uint32_t)a b:(uint32_t)b {
    uint8_t message[9] = {kind};
    OSWriteBigInt32(message, 1, a);
    OSWriteBigInt32(message, 5, b);
    [self.wire input:message length:9];
}

- (void)sendPlace {
    if (!self.wire) {
        IHS_SessionSendMousePosition(session, pointer.x, pointer.y);
        return;
    }
    float x = pointer.x, y = pointer.y;
    uint32_t a, b;
    memcpy(&a, &x, 4);
    memcpy(&b, &y, 4);
    [self wireTwo:2 a:a b:b];
}

- (void)sendMove:(int)dx by:(int)dy {
    if (self.wire) [self wireTwo:3 a:(uint32_t)dx b:(uint32_t)dy];
    else IHS_SessionSendMouseMovement(session, dx, dy);
}

- (void)sendButton:(IHS_StreamInputMouseButton)button down:(BOOL)down {
    if (self.wire) {
        // As Windows' MOUSEEVENTF_...
        uint32_t flag = button == IHS_MOUSE_BUTTON_RIGHT ? 8 : button == IHS_MOUSE_BUTTON_MIDDLE ? 0x20 : 2;
        [self wireTwo:4 a:down ? flag : flag * 2 b:0];
    } else if (down) IHS_SessionSendMouseDown(session, button);
    else IHS_SessionSendMouseUp(session, button);
}

- (void)sendWheel:(BOOL)up {
    if (self.wire) [self wireTwo:4 a:0x800 b:(uint32_t)(up ? 120 : -120)];
    else IHS_SessionSendMouseWheel(session, up ? IHS_MOUSE_WHEEL_UP : IHS_MOUSE_WHEEL_DOWN);
}

- (void)sendText:(NSString *)text {
    if (!self.wire) {
        IHS_SessionSendText(session, text.UTF8String);
        return;
    }
    if (self.wire.java) {
        [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *one, NSRange r, NSRange e, BOOL *stop) {
            NSMutableData *message = [NSMutableData dataWithBytes:(const uint8_t[]) {8} length:1];
            [message appendData:[one dataUsingEncoding:NSUTF8StringEncoding]];
            if (message.length < 60) [self.wire input:message.bytes length:message.length];
        }];
        return;
    }
    // The other games take only keys
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 'a' && c <= 'z') c -= 32;
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == ' ') {
            [self wireKey:(uint8_t)c down:YES];
            [self wireKey:(uint8_t)c down:NO];
        }
    }
}

// All gamepads here as one of the other device; in Minecraft Java as its keys and mouse
- (void)wirePad:(PadState)state {
    CFTimeInterval now = CACurrentMediaTime();
    double passed = MIN(now - wireTick, 0.1);
    wireTick = now;
    if (!self.playing) return;
    if (!self.wire.java) {
        if (memcmp(&state, &wirePad, sizeof(state)) == 0) return;
        wirePad = state;
        static const uint16_t names[] = {0x1000, 0x2000, 0x4000, 0x8000, 0x20, 0x400, 0x10, 0x40, 0x80, 0x100, 0x200, 1, 2, 4, 8}; // PAD_A to PAD_RIGHT
        uint16_t buttons = 0;
        for (int i = 0; i < 15; i++) if (state.buttons & 1u << i) buttons |= names[i];
        const float axes[] = {state.lx, state.ly, state.rx, state.ry};
        uint8_t message[14] = {5, 0, (uint8_t)buttons, (uint8_t)(buttons >> 8), (uint8_t)(MIN(MAX(state.lt, 0), 1) * 255), (uint8_t)(MIN(MAX(state.rt, 0), 1) * 255)};
        for (int i = 0; i < 4; i++) OSWriteLittleInt16(message, 6 + i * 2, (uint16_t)(int16_t)(MIN(MAX(axes[i], -1), 1) * 32767));
        [self.wire input:message length:14];
        return;
    }
    uint32_t down = state.buttons | (state.lt > 0.4 ? 1u << 20 : 0) | (state.rt > 0.4 ? 1u << 21 : 0);
    BOOL menu = self.cursorShown;
    if (menu != wireMenu) {
        wireMenu = menu;
        wireStale = down;
    }
    wireStale &= down;
    uint32_t fresh = down & ~wireStale;
    BOOL (^on)(int) = ^BOOL(int button) { return (fresh >> button & 1) != 0; };
    NSMutableSet<NSNumber *> *held = [NSMutableSet new];
    void (^hold)(BOOL, int) = ^(BOOL yes, int what) { if (yes) [held addObject:@(what)]; };
    double wheel = 0;
    hold(on(PAD_START), 0x1B);
    if (menu) {
        double x = fabsf(state.lx) > 0.15 ? state.lx : 0, y = fabsf(state.ly) > 0.15 ? state.ly : 0;
        if (x || y) {
            CGSize size = pictureSize.width > 0 ? pictureSize : CGSizeMake(16, 9);
            pointer.x = MAX(0, MIN(1, pointer.x + x * fabs(x) * passed * 0.8));
            pointer.y = MAX(0, MIN(1, pointer.y - y * fabs(y) * passed * 0.8 * size.width / size.height));
            [self sendPlace];
        }
        hold(on(PAD_A), 1000);
        hold(on(PAD_X), 1001);
        hold(on(PAD_B), 0x1B);
        if (fabsf(state.ry) > 0.3) wheel = state.ry * passed * 12;
    } else {
        const float dead = 0.35;
        hold(state.ly > dead, 'W');
        hold(state.ly < -dead, 'S');
        hold(state.lx < -dead, 'A');
        hold(state.lx > dead, 'D');
        hold(on(PAD_A), 0x20);
        hold(on(PAD_B), 0xA0);
        hold(on(PAD_X), 'F');
        hold(on(PAD_Y), 'E');
        hold(on(PAD_LS), 0xA2);
        hold(on(PAD_RS), 1002);
        hold(on(PAD_UP), 0x74); // F5
        hold(on(PAD_DOWN), 'Q');
        hold(on(PAD_BACK), 'T');
        hold(on(20), 1001);
        hold(on(21), 1000);
        double x = fabsf(state.rx) > 0.08 ? state.rx : 0, y = fabsf(state.ry) > 0.08 ? state.ry : 0;
        restX += x * fabs(x) * passed * 1100;
        restY -= y * fabs(y) * passed * 900;
        int dx = (int)restX, dy = (int)restY;
        restX -= dx;
        restY -= dy;
        if (dx || dy) [self sendMove:dx by:dy];
        static const int earlier[] = {PAD_LB, PAD_LEFT}, later[] = {PAD_RB, PAD_RIGHT};
        uint32_t pressed = fresh & ~wirePad.buttons;
        for (int i = 0; i < 2; i++) {
            if (pressed & 1u << earlier[i]) [self sendWheel:YES];
            if (pressed & 1u << later[i]) [self sendWheel:NO];
        }
    }
    wirePad = state;
    wireWheel = wheel ? wireWheel + wheel : 0;
    while (fabs(wireWheel) >= 1) {
        [self sendWheel:wireWheel > 0];
        wireWheel += wireWheel > 0 ? -1 : 1;
    }
    for (NSNumber *what in wireHeld) if (![held containsObject:what]) [self wireHold:what.intValue down:NO];
    for (NSNumber *what in held) if (![wireHeld containsObject:what]) [self wireHold:what.intValue down:YES];
    wireHeld = held;
}

- (void)wireHold:(int)what down:(BOOL)down {
    static const IHS_StreamInputMouseButton buttons[] = {IHS_MOUSE_BUTTON_LEFT, IHS_MOUSE_BUTTON_RIGHT, IHS_MOUSE_BUTTON_MIDDLE};
    if (what >= 1000) [self sendButton:buttons[what - 1000] down:down];
    else [self wireKey:(uint8_t)what down:down];
}

#pragma mark The end

- (void)endSession {
    if ((!session && !wireOpen) || ending) return;
    [self dropKeyboardAndMouse];
    ending = YES;
    if (wireOpen) {
        [self.wire close];
        return;
    }
    IHS_Session *closing = session;
    IHS_SessionDisconnect(closing);
    // The PC may not answer any more
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self->session == closing) StopSession(closing);
    });
}

- (void)sessionFinished {
    IHS_Session *closing = session;
    if (!closing) return;
    IHS_HIDProvider *pads = provider;
    session = NULL;
    provider = NULL;
    [connectTimer invalidate];
    [padTimer invalidate];
    [link invalidate];
    link = nil;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    BOOL played = connected;
    connected = NO;
    [self dropKeyboardAndMouse];
    InBackground(^{
        IHS_SessionThreadedJoin(closing);
        IHS_SessionDestroy(closing);
        PadProviderDestroy(pads);
        [self.sound stop];
        OnMain(^{ [self sessionClosed:played]; });
    });
}

- (void)sessionClosed:(BOOL)played {
    [self endStartup];
    [AVAudioSession.sharedInstance setCategory:oldCategory withOptions:oldOptions error:nil];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    if (leaving) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    self.pad.hidden = self.video.hidden = self.menuButton.hidden = YES;
    self.card.hidden = NO;
    [self say:T(played ? @"ended" : @"failed") message:T(played ? @"ended.note" : @"error.connect") busy:NO];
}

- (void)background { [self endSession]; }

- (void)leave {
    if (leaving) return;
    leaving = YES;
    if (client) IHS_ClientAuthorizationCancel(client);
    [self closeClient];
    if (session || wireOpen) [self endSession];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

@end

@interface CrystallStreamEntry : NSObject
@end

@implementation CrystallStreamEntry

// Another iPhone or iPad whose game is shown here
+ (UIViewController *)makeWatchController:(id<CrystallWire>)wire name:(NSString *)name strings:(NSString *(^)(NSString *key))strings {
    translate = [strings copy];
    CrystallStreamController *screen = [CrystallStreamController new];
    screen.wire = wire;
    screen.wireName = name;
    screen.modalPresentationStyle = UIModalPresentationFullScreen;
    return screen;
}

+ (UIViewController *)makeViewController:(NSString *)steamGame strings:(NSString *(^)(NSString *key))strings {
    translate = [strings copy];
    CrystallStreamController *screen = [CrystallStreamController new];
    screen.game = steamGame;
    screen.modalPresentationStyle = UIModalPresentationFullScreen;
    return screen;
}

@end
