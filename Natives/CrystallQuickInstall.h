#import <Foundation/Foundation.h>

// One-tap installs of popular mods (Fabric API, Sodium, Iris, ...) from Modrinth into the
// selected profile: picks the newest version for the profile's Minecraft version and mod
// loader, checks the file's SHA-1, and also installs the mods it needs.
@interface CrystallQuickInstall : NSObject

// Called on the main thread whenever something the Home page shows changed
@property(class, nonatomic, copy) void (^changed)(void);

// For the Home page: the profile's loader and Minecraft version, and each mod with
// its name, icon and state (installed, installing, unsupported, error)
+ (NSDictionary *)stateForSelectedProfile;

// The selected profile's game folder (mods, resourcepacks, shaderpacks are in it)
+ (NSString *)gameFolder;

// Installs one mod (a slug from the list), or "pack" for the performance pack
+ (void)install:(NSString *)slug;

// {loader, mc} of the selected profile; both "" when it is plain Minecraft or not downloaded yet
+ (NSDictionary *)targetOfSelectedProfile;

// Gets mods by the ids that mod loaders name, with what they need. done: on the main thread, with the ids that did not work
+ (void)installMods:(NSArray<NSString *> *)ids done:(void (^)(NSArray<NSString *> *failed, NSString *error))done;

@end
