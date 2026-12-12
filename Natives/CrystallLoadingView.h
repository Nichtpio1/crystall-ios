#import <UIKit/UIKit.h>

// Shown over the game view from the moment Play is pressed until Minecraft draws its first frame.
// It follows the launch through the log (Java, mod loader, mods, graphics) and goes away by itself.
@interface CrystallLoadingView : UIView
- (instancetype)initWithFrame:(CGRect)frame metadata:(NSDictionary *)metadata;
@end

#ifdef __cplusplus
extern "C" {
#endif
// Called by the log thread with every chunk of log text (cheap while no launch is shown)
void CrystallLoadingNoteLog(const char *text);
// Called on every buffer swap of the game; the first one ends the loading screen
void CrystallLoadingFirstFrame(void);
// The game renders with Vulkan, whose frames do not pass through the swap above
void CrystallLoadingUsesVulkan(void);
// The game ended (crash or exit): remove the loading screen so the log is visible
void CrystallLoadingGameEnded(void);
// The loading screen's crystal as a sharp icon, in the colour chosen in Settings > General
UIImage *CrystallCrystalIcon(CGFloat size);
#ifdef __cplusplus
}
#endif
