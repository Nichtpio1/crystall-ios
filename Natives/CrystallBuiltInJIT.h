#import <UIKit/UIKit.h>

// Built-in JIT: Crystall's own helper extension (PlugIns/CrystallJITHelper.appex, StikJIT inside)
// attaches the debugger, so JIT needs no StikDebug. Needs iOS 17.4+, LocalDevVPN connected and a
// pairing file: imported, or made on the device itself on iOS 27+ (CrystallPairing.framework).
@interface CrystallBuiltInJIT : NSObject

// The helper is in this build and can run here (iOS 17.4+, not inside LiveContainer)
+ (BOOL)helperInstalled;
// On-device pairing is in this build and can run here (iOS 27+)
+ (BOOL)pairingAvailable;
+ (BOOL)hasPairingFile;
// JIT method is Built-in (Settings > Debug), it is installed and has a pairing file: Play uses it
// instead of StikDebug
+ (BOOL)shouldUse;
// JIT method is "No JIT": Minecraft Java runs on Java 21's Zero VM (lib/zero, an interpreter that makes no machine
// code), which needs neither StikDebug nor built-in JIT, only much slower. The Java 21 home to use, or nil when the
// setting is off or this build has no Zero VM.
+ (NSString *)noJITJavaHome;
// Opens StikDebug, which then enables JIT for this run of Crystall with the script Java needs
+ (NSURL *)stikDebugURL;

// Asks the helper to enable JIT for Crystall. failed(reason) runs on the main queue if it could not
// (the caller then falls back to StikDebug); on success nothing is called: Crystall notices JIT itself.
+ (void)enableJITOrElse:(void (^)(NSString *reason))failed;
// The same with a script of the caller's (the game engine's madeira-jit.js), sent on every device
+ (void)enableJITWithScript:(NSData *)script orElse:(void (^)(NSString *reason))failed;

// Settings actions; each shows its result in an alert over `screen`
+ (void)importPairingFileFrom:(UIViewController *)screen;
+ (void)pairThisDeviceFrom:(UIViewController *)screen;
+ (void)checkFrom:(UIViewController *)screen;
+ (void)resetDiskImageFrom:(UIViewController *)screen;

@end
