#import <UIKit/UIKit.h>

// "Mods & more": search Modrinth and CurseForge for mods, resource packs,
// shaders, data packs, worlds and modpacks, and install them into a profile.
// The page is resources/browse.html; this class downloads and places the files.
@interface ContentBrowserViewController : UIViewController

- (NSString *)imageName;

// Unpacks a zip with a world into a folder of worlds; answers with the new folder's name
+ (NSString *)extractWorld:(NSString *)zipPath name:(NSString *)fallbackName into:(NSString *)saves error:(NSString **)errorOut;

@end
