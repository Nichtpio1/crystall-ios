// Feeds a made-up picture and sound to the clip recorder on a Mac and looks at the file that comes out.
//   clang -fobjc-arc -INatives scripts/clip_test.m Natives/CrystallClipBuffer.m -framework Foundation -framework AVFoundation \
//     -framework CoreMedia -framework CoreVideo -framework UniformTypeIdentifiers -o clip_test && ./clip_test
#import "CrystallClipBuffer.h"

static const int W = 2360, H = 1640; // an iPad Air

static CMSampleBufferRef picture(double at, double clock) {
    static CVPixelBufferPoolRef pool;
    if (!pool) CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)@{(id)kCVPixelBufferWidthKey: @(W), (id)kCVPixelBufferHeightKey: @(H),
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange), (id)kCVPixelBufferIOSurfacePropertiesKey: @{}}, &pool);
    CVPixelBufferRef pixels = NULL;
    CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &pixels);
    CVPixelBufferLockBaseAddress(pixels, 0);
    // The brightness tells the second: 30 + 2 for each
    memset(CVPixelBufferGetBaseAddressOfPlane(pixels, 0), 30 + 2 * (int)at, CVPixelBufferGetBytesPerRowOfPlane(pixels, 0) * H);
    memset(CVPixelBufferGetBaseAddressOfPlane(pixels, 1), 128, CVPixelBufferGetBytesPerRowOfPlane(pixels, 1) * H / 2);
    CVPixelBufferUnlockBaseAddress(pixels, 0);
    CMVideoFormatDescriptionRef format;
    CMVideoFormatDescriptionCreateForImageBuffer(NULL, pixels, &format);
    CMSampleTimingInfo time = {kCMTimeInvalid, CMTimeMakeWithSeconds(clock + at, 1000000000), kCMTimeInvalid};
    CMSampleBufferRef buffer;
    CMSampleBufferCreateReadyWithImageBuffer(NULL, pixels, format, &time, &buffer);
    CFRelease(format);
    CVPixelBufferRelease(pixels);
    return buffer;
}

static CMSampleBufferRef sound(double at, double clock) {
    AudioStreamBasicDescription about = {44100, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    static CMAudioFormatDescriptionRef format;
    if (!format) CMAudioFormatDescriptionCreate(NULL, &about, 0, NULL, 0, NULL, NULL, &format);
    size_t frames = 4410;
    CMBlockBufferRef block;
    CMBlockBufferCreateWithMemoryBlock(NULL, NULL, frames * 4, NULL, NULL, 0, frames * 4, kCMBlockBufferAssureMemoryNowFlag, &block);
    int16_t *data;
    CMBlockBufferGetDataPointer(block, 0, NULL, NULL, (char **)&data);
    for (size_t i = 0; i < frames; i++) data[2 * i] = data[2 * i + 1] = (int16_t)(8000 * sin((at + i / 44100.0) * 440 * 2 * M_PI));
    CMSampleBufferRef buffer;
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, format, frames, CMTimeMakeWithSeconds(clock + at, 1000000000), NULL, &buffer);
    CFRelease(block);
    return buffer;
}

static int failed;
static void check(BOOL ok, NSString *what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what.UTF8String); if (!ok) failed = 1; }

// Which second is on the picture at this place of the file? Read as the encoder got it, without going through colours
static double secondAt(AVAsset *asset, double at) {
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    AVAssetReaderTrackOutput *track = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:[asset tracksWithMediaType:AVMediaTypeVideo].firstObject
        outputSettings:@{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)}];
    [reader addOutput:track];
    reader.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(at, 600), CMTimeMakeWithSeconds(1, 600));
    [reader startReading];
    CMSampleBufferRef sample = [track copyNextSampleBuffer];
    if (!sample) { printf("no picture at %.1f: %s\n", at, reader.error.description.UTF8String); return -1; }
    CVPixelBufferRef pixels = CMSampleBufferGetImageBuffer(sample);
    CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    int light = *(uint8_t *)CVPixelBufferGetBaseAddressOfPlane(pixels, 0);
    CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    CFRelease(sample);
    return (light - 30) / 2.0;
}

static void run(double length, double moment, double clock, BOOL withSound, double expected) {
    printf("-- %.0f s, saved at %.1f, clock %.0f, sound %d\n", length, moment, clock, withSound);
    CrystallClipBuffer *clips = [[CrystallClipBuffer alloc] initWithSeconds:30];
    NSDate *start = NSDate.date;
    __block NSError *result = nil;
    __block BOOL done = NO, asked = NO;
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"clip test.mp4"]];
    for (int i = 0; i < length * 30; i++) {
        @autoreleasepool {
            double at = i / 30.0;
            // Faster than real, but not so fast that the encoder drops pictures
            while (-start.timeIntervalSinceNow * 2 < at) usleep(1000);
            CMSampleBufferRef p = picture(at, clock);
            [clips addVideo:p];
            CFRelease(p);
            if (withSound && i % 3 == 0) {
                CMSampleBufferRef s = sound(at, clock);
                [clips addAudio:s];
                CFRelease(s);
            }
            if (!asked && at >= moment) {
                asked = YES;
                [clips saveUntil:CMTimeMakeWithSeconds(clock + moment, 1000000000) to:file done:^(NSError *error) { result = error; done = YES; }];
            }
        }
    }
    for (int i = 0; i < 300 && !done; i++) usleep(100000);
    check(done && !result, [NSString stringWithFormat:@"saved %@", result ?: @""]);
    if (!done || result) return;
    AVAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
    double seconds = CMTimeGetSeconds(asset.duration);
    AVAssetTrack *video = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    NSArray *audio = [asset tracksWithMediaType:AVMediaTypeAudio];
    printf("     %.2f s, %.0fx%.0f, %lu sound, %llu bytes\n", seconds, video.naturalSize.width, video.naturalSize.height, (unsigned long)audio.count, [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil].fileSize);
    check(fabs(seconds - expected) < 0.5, [NSString stringWithFormat:@"length, wanted %.1f", expected]);
    check(audio.count == (withSound ? 1 : 0), @"sound");
    check(video.naturalSize.width == 1920, @"size");
    double first = secondAt(asset, 0.05), last = secondAt(asset, seconds - 0.2);
    printf("     from second %.1f to %.1f\n", first, last);
    check(fabs(first - (moment - expected)) < 1.6 && fabs(last - moment) < 1.6, @"the right seconds");
    [clips stop];
}

int main(void) {
    setlinebuf(stdout);
    @autoreleasepool {
        run(50, 45.3, 100000, YES, 30);
        run(20, 14.5, 5, YES, 14.5);
        run(44, 41, 777, NO, 30);
    }
    return failed;
}
