#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// What covers a stream while it connects: Crystall's controller, the cable, or a video or picture of one's own.
// Chosen on the Steam page. Natives/steamstream/CrystallStream.m, a library of its own, finds this class by its name.
typedef NS_ENUM(NSInteger, CrystallStartupKind) { // the numbers are what "crystall.stream.startup" holds
    CrystallStartupController = 1, CrystallStartupOff = 2, CrystallStartupCable = 3, CrystallStartupOwn = 4,
};

@interface CrystallStartup : UIView

+ (CrystallStartupKind)chosenKind;
// Loaded early, so that it can start at once. nil: switched off, or iOS is set to less motion or reads the screen aloud
+ (nullable instancetype)chosen;
// The words under the cable, and whether the other side is a computer
@property(nonatomic, copy, nullable) NSString *words;
@property(nonatomic) BOOL computer;
// It is on its way out: what is behind it can be heard
@property(nonatomic, copy, nullable) void (^leaving)(void);
@property(nonatomic, copy, nullable) void (^gone)(void);
@property(nonatomic, copy, nullable) void (^tapped)(void);

- (void)play;
// The stream is there, but keep it covered for so many seconds. Every animation also comes to its own end
- (void)connected:(NSTimeInterval)wait;
- (void)failed;
- (void)end;

// Once over the whole screen, without a stream
+ (void)watchOn:(UIViewController *)presenter;

// One's own file: checked and moved into Crystall's folder. Slow, not for the main thread. Returns what is wrong with it, or nil
+ (nullable NSString *)useFile:(NSURL *)source;
+ (BOOL)hasOwnFile;

@end

NS_ASSUME_NONNULL_END
