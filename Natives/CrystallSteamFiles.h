#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Valve's client files for the PC games' engine (its "BCD Dock"): Crystall downloads and replaces them by itself, so
// nobody has to find the button for it in the engine's settings. Same files, checksums and steps as the engine's own
// installer (SteamRuntime.swift in Crystall Games).
@interface CrystallSteamFiles : NSObject
// The files are missing, or a Steam that updated itself put files there the engine cannot use
+ (BOOL)needed;
// Downloads and checks what is needed, with a progress window over the presenter; then `then` (at once if nothing is needed)
+ (void)downloadFrom:(UIViewController *)presenter then:(void (^)(void))then;
// Puts the downloaded files in place. The engine must be loaded, and no game may have run since Crystall started.
+ (void)installWithEngine:(NSString *)enginePath;
@end

// Gives Minecraft Legends Crystall's current button layout, unless the player moved the buttons. Before the engine is
// loaded, which reads its library once. Also gives every PC game's sticks an area to work in, and Legends a resolution it runs well at.
void CrystallUpdateGameEntries(void);

NS_ASSUME_NONNULL_END
