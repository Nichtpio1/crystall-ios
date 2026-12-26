#import <AVFoundation/AVFoundation.h>

// Keeps the last seconds of a picture with sound in memory, already encoded, and writes them to a file when asked.
// No UIKit in here: scripts/clip_test.m runs it on a Mac.
@interface CrystallClipBuffer : NSObject

- (instancetype)initWithSeconds:(double)seconds;

// Turns the picture in the file, for buffers that come lying on their side
@property(nonatomic) CGAffineTransform turn;

// From any thread, one after the other
- (void)addVideo:(CMSampleBufferRef)buffer;
- (void)addAudio:(CMSampleBufferRef)buffer;

// Writes what was seen until this moment (of the buffers' clock) to an mp4. done: on some thread
- (void)saveUntil:(CMTime)moment to:(NSURL *)file done:(void (^)(NSError *error))done;

- (void)stop;

@end
