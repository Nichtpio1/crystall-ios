#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "CrystallClipBuffer.h"

// The encoder hands out pieces of two seconds; only the newest ones are kept
static const double CBPiece = 2;

@interface CBSegment : NSObject
@property(nonatomic) NSData *data;
@property(nonatomic) CMTime start, end;
@end
@implementation CBSegment
@end

@interface CrystallClipBuffer () <AVAssetWriterDelegate>
@end

@implementation CrystallClipBuffer {
    double _seconds;
    dispatch_queue_t _queue;
    AVAssetWriter *_writer;
    AVAssetWriterInput *_video, *_audio;
    NSData *_head;
    NSMutableArray<CBSegment *> *_segments;
    CMTime _last;
    CMFormatDescriptionRef _sound;
    NSMutableArray<void (^)(void)> *_waiting;
}

- (instancetype)initWithSeconds:(double)seconds {
    self = [super init];
    _seconds = seconds;
    _turn = CGAffineTransformIdentity;
    _queue = dispatch_queue_create("crystall.clips", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    _segments = [NSMutableArray new];
    _waiting = [NSMutableArray new];
    _last = kCMTimeInvalid;
    return self;
}

- (void)dealloc { if (_sound) CFRelease(_sound); }

- (void)startWith:(CMSampleBufferRef)buffer {
    CMVideoDimensions size = CMVideoFormatDescriptionGetDimensions(CMSampleBufferGetFormatDescription(buffer));
    if (size.width < 2 || size.height < 2) return;
    // Never more than 1920 on the long side, and even numbers for the encoder
    double by = MIN(1, 1920.0 / MAX(size.width, size.height));
    int width = (int)(size.width * by / 2) * 2, height = (int)(size.height * by / 2) * 2;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithContentType:UTTypeMPEG4Movie];
    writer.outputFileTypeProfile = AVFileTypeProfileMPEG4AppleHLS;
    writer.preferredOutputSegmentInterval = CMTimeMakeWithSeconds(CBPiece, 600);
    CMTime start = CMSampleBufferGetPresentationTimeStamp(buffer);
    writer.initialSegmentStartTime = start;
    writer.delegate = self;
    _video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(width), AVVideoHeightKey: @(height),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(MIN(10000000, width * height * 5)), AVVideoMaxKeyFrameIntervalDurationKey: @(CBPiece),
            AVVideoAllowFrameReorderingKey: @NO, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel},
    }];
    _video.expectsMediaDataInRealTime = YES;
    _video.transform = _turn;
    [writer addInput:_video];
    _audio = nil;
    if (_sound) {
        _audio = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:@{
            AVFormatIDKey: @(kAudioFormatMPEG4AAC), AVSampleRateKey: @44100, AVNumberOfChannelsKey: @2, AVEncoderBitRateKey: @128000}];
        _audio.expectsMediaDataInRealTime = YES;
        [writer addInput:_audio];
    }
    _head = nil;
    [_segments removeAllObjects];
    if (![writer startWriting]) {
        NSLog(@"[Clips] The encoder did not start: %@", writer.error);
        return;
    }
    [writer startSessionAtSourceTime:start];
    _writer = writer;
}

- (void)drop {
    AVAssetWriter *writer = _writer;
    _writer = nil;
    _video = _audio = nil;
    // Its delegate cannot be taken away once it runs; what it still sends is not listened to
    if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
}

- (void)addVideo:(CMSampleBufferRef)buffer {
    if (!CMSampleBufferDataIsReady(buffer) || !CMSampleBufferGetImageBuffer(buffer)) return;
    CFRetain(buffer);
    dispatch_async(_queue, ^{
        CMTime now = CMSampleBufferGetPresentationTimeStamp(buffer);
        // The app was away, or the encoder was taken from it: start anew
        BOOL gap = CMTIME_IS_VALID(self->_last) && fabs(CMTimeGetSeconds(CMTimeSubtract(now, self->_last))) > 5;
        if (self->_writer && (gap || self->_writer.status != AVAssetWriterStatusWriting)) {
            if (self->_writer.error) NSLog(@"[Clips] The encoder stopped: %@", self->_writer.error);
            [self drop];
        }
        BOOL first = !CMTIME_IS_VALID(self->_last) || gap;
        if (first || CMTimeCompare(now, self->_last) > 0) {
            if (!self->_writer) [self startWith:buffer];
            if (self->_writer && self->_video.readyForMoreMediaData) [self->_video appendSampleBuffer:buffer];
            self->_last = now;
        }
        CFRelease(buffer);
    });
}

- (void)addAudio:(CMSampleBufferRef)buffer {
    if (!CMSampleBufferDataIsReady(buffer)) return;
    CFRetain(buffer);
    dispatch_async(_queue, ^{
        if (!self->_sound) {
            CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(buffer);
            if (format) self->_sound = (CMFormatDescriptionRef)CFRetain(format);
            // There is sound after all: the file needs a place for it
            if (self->_writer) [self drop];
        } else if (self->_writer.status == AVAssetWriterStatusWriting && self->_audio.readyForMoreMediaData) [self->_audio appendSampleBuffer:buffer];
        CFRelease(buffer);
    });
}

- (void)assetWriter:(AVAssetWriter *)writer didOutputSegmentData:(NSData *)data segmentType:(AVAssetSegmentType)type segmentReport:(AVAssetSegmentReport *)report {
    dispatch_async(_queue, ^{
        if (writer != self->_writer) return;
        if (type == AVAssetSegmentTypeInitialization) {
            self->_head = data;
            return;
        }
        CBSegment *one = [CBSegment new];
        one.data = data;
        one.start = one.end = kCMTimeInvalid;
        for (AVAssetSegmentTrackReport *track in report.trackReports) {
            if (![track.mediaType isEqualToString:AVMediaTypeVideo]) continue;
            one.start = track.earliestPresentationTimeStamp;
            one.end = CMTimeAdd(one.start, track.duration);
        }
        if (!CMTIME_IS_VALID(one.end)) one.start = one.end = self->_last;
        [self->_segments addObject:one];
        // One more on each side: the first is cut, and the last is only half full when someone asks
        double keep = self->_seconds + 2 * CBPiece;
        while (self->_segments.count > 1 && CMTimeGetSeconds(CMTimeSubtract(one.end, self->_segments[0].end)) > keep) [self->_segments removeObjectAtIndex:0];
        NSArray *asked = self->_waiting.copy;
        [self->_waiting removeAllObjects];
        for (void (^next)(void) in asked) next();
    });
}

static NSError *CBError(NSString *text) { return [NSError errorWithDomain:@"CrystallClips" code:1 userInfo:@{NSLocalizedDescriptionKey: text}]; }

- (void)saveUntil:(CMTime)moment to:(NSURL *)file done:(void (^)(NSError *))done {
    __block BOOL went = NO;
    void (^write)(void) = ^{
        if (went) return;
        went = YES;
        [self write:moment to:file done:done];
    };
    __block __weak void (^weakLook)(void);
    void (^look)(void) = ^{
        // The piece with that moment in it is still being encoded
        CBSegment *last = self->_segments.lastObject;
        if (last && CMTimeCompare(last.end, moment) >= 0) write();
        else if (!went) [self->_waiting addObject:weakLook];
    };
    weakLook = look;
    dispatch_async(_queue, ^{ look(); });
    // The picture may stand still, and then nothing more comes
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((CBPiece * 2 + 1) * NSEC_PER_SEC)), _queue, ^{
        (void)look;
        write();
    });
}

- (void)write:(CMTime)moment to:(NSURL *)file done:(void (^)(NSError *))done {
    if (!_head || !_segments.count) {
        done(CBError(@"nothing"));
        return;
    }
    NSURL *raw = [[file URLByDeletingPathExtension] URLByAppendingPathExtension:@"part.mp4"];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtURL:raw error:nil];
    [fm removeItemAtURL:file error:nil];
    NSMutableData *all = _head.mutableCopy;
    CMTime from = _segments[0].start, until = _segments.lastObject.end;
    for (CBSegment *one in _segments) [all appendData:one.data];
    NSError *error = nil;
    if (![all writeToURL:raw options:0 error:&error]) {
        done(error);
        return;
    }
    // Photos wants an ordinary file, not one in pieces, and it has to begin at the right second
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:raw options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    [asset loadValuesAsynchronouslyForKeys:@[@"tracks", @"duration"] completionHandler:^{
        AVAssetTrack *video = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        AVAssetExportSession *export = video ? [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetPassthrough] : nil;
        if (!export) {
            [fm removeItemAtURL:raw error:nil];
            done([asset statusOfValueForKey:@"tracks" error:nil] == AVKeyValueStatusFailed ? CBError(@"the pieces do not fit") : CBError(@"no picture"));
            return;
        }
        // Whatever clock the file has, its end is the end of the last piece
        CMTime end = CMTimeRangeGetEnd(video.timeRange), late = CMTimeSubtract(until, moment);
        if (CMTIME_IS_NUMERIC(late) && CMTimeCompare(late, kCMTimeZero) > 0 && CMTimeCompare(late, CMTimeSubtract(until, from)) < 0) end = CMTimeSubtract(end, late);
        CMTime length = CMTimeSubtract(CMTimeSubtract(until, from), CMTimeMaximum(CMTimeSubtract(until, moment), kCMTimeZero));
        length = CMTimeMinimum(length, CMTimeMakeWithSeconds(self->_seconds, 600));
        if (!CMTIME_IS_NUMERIC(length) || CMTimeCompare(length, kCMTimeZero) <= 0) length = CMTimeMakeWithSeconds(self->_seconds, 600);
        export.timeRange = CMTimeRangeMake(CMTimeMaximum(CMTimeSubtract(end, length), kCMTimeZero), length);
        export.outputURL = file;
        export.outputFileType = AVFileTypeMPEG4;
        export.shouldOptimizeForNetworkUse = YES;
        [export exportAsynchronouslyWithCompletionHandler:^{
            [fm removeItemAtURL:raw error:nil];
            done(export.status == AVAssetExportSessionStatusCompleted ? nil : export.error ?: CBError(@"export"));
        }];
    }];
}

- (void)stop {
    dispatch_async(_queue, ^{
        [self drop];
        [self->_segments removeAllObjects];
        self->_head = nil;
        self->_last = kCMTimeInvalid;
    });
}

@end
