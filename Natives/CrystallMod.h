#import <Foundation/Foundation.h>

// Crystall's own mod (mods/crystall-mod): new menus, a HUD, zoom and more, with Crystall Metal and Bobby inside.
// It stays in the app and is no file in the mods folder: Fabric gets its path. The choice belongs to the profile.
@interface CrystallMod : NSObject

// The mod for this Minecraft version and mod loader, or nil when there is none
+ (NSString *)pathForMinecraft:(NSString *)version loader:(NSString *)loader;

// The mod for the selected profile when it is switched on and there is one, otherwise nil
+ (NSString *)pathForLaunch:(id)launchTarget;

+ (BOOL)isOnFor:(NSDictionary *)profile;
// profile: its key in PLProfiles
+ (BOOL)switch:(BOOL)on forProfile:(NSString *)key;

@end
