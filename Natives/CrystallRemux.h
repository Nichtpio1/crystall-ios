#import <Foundation/Foundation.h>

// Turns an MKV or WebM video into an MP4 that iOS can play, without re-encoding it: the picture and
// sound are copied as they are, so it takes about as long as copying the file. Needs FFmpeg
// (scripts/build_ffmpeg_ios.sh); a build without it refuses with CrystallRemuxErrorUnavailable.

NS_ASSUME_NONNULL_BEGIN

extern NSString *const CrystallRemuxErrorDomain;

typedef NS_ENUM(NSInteger, CrystallRemuxError) {
    CrystallRemuxErrorUnavailable = 1, // this build has no FFmpeg
    CrystallRemuxErrorUnreadable,      // not a video file that could be read
    CrystallRemuxErrorNoVideo,         // no picture in it
    CrystallRemuxErrorUnsupportedVideo,// the picture is in a format iOS can't play: userInfo[@"codec"]
    CrystallRemuxErrorNoSpace,         // not enough free storage for the MP4
    CrystallRemuxErrorFailed,          // anything else: userInfo[NSLocalizedFailureReasonErrorKey]
};

@interface CrystallRemux : NSObject

@property(class, nonatomic, readonly) BOOL available;

// mkv and webm: files iOS can't play, which remux:to: can turn into one it can
+ (BOOL)needsRemux:(NSString *)extension;

// Blocks while it works: call it off the main thread. progress gets 0...1 now and then.
+ (BOOL)remux:(NSString *)source to:(NSString *)target progress:(nullable void (^)(double fraction))progress
        error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
